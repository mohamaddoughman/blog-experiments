using System.Data;
using Microsoft.EntityFrameworkCore;
using StackExchange.Redis;

namespace LockLab;

public enum Outcome
{
    Booked,
    SeatTaken,
}

/// <summary>Per-request settings, from the query string.</summary>
/// <param name="WorkMs">Time spent between reading the seat and writing it: the call to the payment provider.</param>
/// <param name="LockTtlMs">How long the Redis lock lives if nobody releases it.</param>
/// <param name="PollMs">How long a request waits before asking Redis for the lock again.</param>
public sealed record Settings(int WorkMs, int LockTtlMs, int PollMs);

/// <summary>
/// Booking seat 12A when the decision can't fit in one SQL statement: read the seat, do some work (charge the
/// card), then write. Lab 03 showed that without protection this double-books. Here are the tools that protect
/// the gap, each with a different idea of WHERE the lock lives:
///
///   no-lock              nowhere                         (the broken baseline)
///   db-updlock           in SQL Server, on the seat row  (pessimistic: wait before reading)
///   optimistic           nowhere; checked at the write   (optimistic: detect a change, don't prevent it)
///   redis-lock           in Redis, on a key              (pessimistic, outside the database)
///   conditional-update   no gap at all                   (lab 03's fix, for when the rule DOES fit one statement)
/// </summary>
public static class Variants
{
    public static readonly IReadOnlyList<string> Names =
        ["no-lock", "db-updlock", "optimistic", "redis-lock", "conditional-update"];

    public static Task<Outcome> RunAsync(
        string variant, IServiceProvider services, string customer, Settings settings, CancellationToken ct) =>
        variant switch
        {
            "no-lock" => ReadWorkWriteAsync(services.GetRequiredService<BookingDb>(), customer, settings, ct),
            "db-updlock" => DbUpdLockAsync(services.GetRequiredService<BookingDb>(), customer, settings, ct),
            "optimistic" => OptimisticAsync(services.GetRequiredService<VersionedDb>(), customer, settings, ct),
            "redis-lock" => RedisLockAsync(
                services.GetRequiredService<BookingDb>(), services.GetRequiredService<IConnectionMultiplexer>(),
                customer, settings, ct),
            "conditional-update" => ConditionalUpdateAsync(services.GetRequiredService<BookingDb>(), customer, ct),
            _ => throw new ArgumentOutOfRangeException(nameof(variant), variant, "Unknown variant."),
        };

    // ---------------------------------------------------------------------------------------------------------
    // no-lock: read, work, write. BROKEN (lab 03's read-modify-write, now with a payment call in the middle).
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> ReadWorkWriteAsync(BookingDb db, string customer, Settings s, CancellationToken ct)
    {
        var seat = await db.Seats.SingleAsync(x => x.Id == Schema.SeatId, ct);   // READ
        if (seat.BookedBy is not null)
        {
            return Outcome.SeatTaken;
        }

        await DoWorkAsync(s, ct);                                                // WORK (charge the card)

        seat.BookedBy = customer;                                                // WRITE: last writer wins
        await db.SaveChangesAsync(ct);
        return Outcome.Booked;
    }

    // ---------------------------------------------------------------------------------------------------------
    // db-updlock: lock the row in SQL Server BEFORE reading it, and keep the lock until commit.
    //   SELECT ... WITH (UPDLOCK) takes a U lock: only one transaction can hold it, so the next customer waits
    //   here, before its read, until the first one commits. Then it reads "booked" and leaves.
    //   The transaction is required: without it, the lock is released as soon as the SELECT ends.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> DbUpdLockAsync(BookingDb db, string customer, Settings s, CancellationToken ct)
    {
        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.ReadCommitted, ct);

        var seat = await db.Seats
            .FromSql($"SELECT * FROM dbo.Seats WITH (UPDLOCK, ROWLOCK) WHERE Id = {Schema.SeatId}")
            .SingleAsync(ct);                                                    // READ, holding the lock
        if (seat.BookedBy is not null)
        {
            return Outcome.SeatTaken;                                            // dispose = rollback, lock released
        }

        await DoWorkAsync(s, ct);                                                // everyone else waits during this

        seat.BookedBy = customer;
        await db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);                                       // lock released here
        return Outcome.Booked;
    }

    // ---------------------------------------------------------------------------------------------------------
    // optimistic: don't lock anything. Read the seat AND its rowversion, work, then write only if the row is
    // unchanged:  UPDATE Seats SET BookedBy = @me WHERE Id = 1 AND Version = @versionIRead
    //   0 rows changed -> someone booked it since my read -> DbUpdateConcurrencyException -> "taken".
    //   Nobody waits. The losers find out at the end, after doing their work (here: after "charging the card").
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> OptimisticAsync(VersionedDb db, string customer, Settings s, CancellationToken ct)
    {
        var seat = await db.Seats.SingleAsync(x => x.Id == Schema.SeatId, ct);   // READ (+ Version)
        if (seat.BookedBy is not null)
        {
            return Outcome.SeatTaken;
        }

        await DoWorkAsync(s, ct);

        seat.BookedBy = customer;
        try
        {
            await db.SaveChangesAsync(ct);                                       // WRITE ... AND Version = @read
            return Outcome.Booked;
        }
        catch (DbUpdateConcurrencyException)
        {
            // The row changed since I read it. For a seat, that can only mean someone booked it.
            // (For other data you'd reload and retry; here there's nothing to retry.)
            return Outcome.SeatTaken;
        }
    }

    // ---------------------------------------------------------------------------------------------------------
    // redis-lock: a lock that lives in Redis, shared by every API instance.
    //   Acquire:  SET lock:seat:1 <my token> NX PX <ttl>   (NX = only if the key doesn't exist)
    //   Not acquired -> wait PollMs (default 10) and try again: Redis has no "wait for the lock" command, so
    //   every waiter keeps asking. SQL Server, by contrast, queues waiters and wakes the next one itself.
    //   Release:  delete the key ONLY if it still holds my token (a Lua script, so the check and the delete are
    //             one step). Otherwise a slow request could delete a lock that already expired and now belongs to
    //             someone else.
    //   The TTL is the safety net if an instance crashes while holding the lock. It is also the weak spot:
    //   if the work takes longer than the TTL, the lock disappears while you're still working.
    // ---------------------------------------------------------------------------------------------------------
    private const string ReleaseScript =
        "if redis.call('GET', KEYS[1]) == ARGV[1] then return redis.call('DEL', KEYS[1]) else return 0 end";

    private static async Task<Outcome> RedisLockAsync(
        BookingDb db, IConnectionMultiplexer redis, string customer, Settings s, CancellationToken ct)
    {
        var cache = redis.GetDatabase();
        RedisKey key = $"lock:seat:{Schema.SeatId}";
        RedisValue token = Guid.NewGuid().ToString("N");
        var giveUpAt = DateTime.UtcNow.AddSeconds(30);

        while (!await cache.StringSetAsync(key, token, TimeSpan.FromMilliseconds(s.LockTtlMs), When.NotExists))
        {
            if (DateTime.UtcNow > giveUpAt)
            {
                throw new TimeoutException("Could not get the Redis lock within 30 s.");
            }

            await Task.Delay(s.PollMs, ct);                                      // poll
        }

        try
        {
            return await ReadWorkWriteAsync(db, customer, s, ct);                // the no-lock code, now protected
        }
        finally
        {
            await cache.ScriptEvaluateAsync(ReleaseScript, [key], [token]);
        }
    }

    // ---------------------------------------------------------------------------------------------------------
    // conditional-update: lab 03's fix. One statement, no gap, no lock to manage.
    //   It ignores WORK_MS: there's no "between read and write" to put it in. Shown as the speed limit.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> ConditionalUpdateAsync(BookingDb db, string customer, CancellationToken ct)
    {
        var rows = await db.Seats
            .Where(x => x.Id == Schema.SeatId && x.BookedBy == null)
            .ExecuteUpdateAsync(set => set.SetProperty(x => x.BookedBy, customer), ct);

        return rows == 1 ? Outcome.Booked : Outcome.SeatTaken;
    }

    private static Task DoWorkAsync(Settings s, CancellationToken ct) =>
        s.WorkMs > 0 ? Task.Delay(s.WorkMs, ct) : Task.CompletedTask;
}
