using System.Data;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace RaceLab;

public enum Outcome
{
    Booked,
    SeatTaken,
}

/// <summary>
/// Six ways to book seat 12A. The first three are broken, the last three are correct (or look correct).
///
/// Two designs:
/// - "Booking rows" (variants 1-4): a booking is a row in Bookings. Check "is there a row for this seat?", then insert one.
/// - "Seat row" (variants 5-6): the seat has a BookedBy column. Read it, then set it.
///
/// <c>windowMs</c> widens the gap between the check and the write (a slow payment call, a log line, a GC pause...).
/// It defaults to 0: the race happens without it, it only makes it easier to see.
/// </summary>
public static class Variants
{
    public static readonly IReadOnlyList<string> Names =
    [
        "naive",
        "transaction",
        "app-lock",
        "unique-index",
        "seat-read-modify-write",
        "seat-conditional-update",
    ];

    public static Task<Outcome> RunAsync(string variant, BookingDb db, string customer, int windowMs, CancellationToken ct) =>
        variant switch
        {
            "naive" => CheckThenInsertAsync(db, customer, windowMs, ct),
            "transaction" => InTransactionAsync(db, customer, windowMs, ct),
            "app-lock" => WithAppLockAsync(db, customer, windowMs, ct),
            "unique-index" => WithUniqueIndexAsync(db, customer, windowMs, ct),
            "seat-read-modify-write" => SeatReadModifyWriteAsync(db, customer, windowMs, ct),
            "seat-conditional-update" => SeatConditionalUpdateAsync(db, customer, ct),
            _ => throw new ArgumentOutOfRangeException(nameof(variant), variant, "Unknown variant."),
        };

    // ---------------------------------------------------------------------------------------------------------
    // 1. naive: check, then insert. The code most of us write first. BROKEN.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> CheckThenInsertAsync(BookingDb db, string customer, int windowMs, CancellationToken ct)
    {
        // CHECK: SELECT ... FROM Bookings WHERE SeatId = 1
        var taken = await db.Bookings.AnyAsync(b => b.SeatId == Schema.SeatId, ct);
        if (taken)
        {
            return Outcome.SeatTaken;
        }

        // <-- THE GAP. Every request that ran the check before the first INSERT committed saw "free",
        //     and all of them are now here, about to insert.
        await WidenTheGapAsync(windowMs, ct);

        // ACT: INSERT INTO Bookings ...
        db.Bookings.Add(new Booking { SeatId = Schema.SeatId, Customer = customer, CreatedAt = DateTime.UtcNow });
        await db.SaveChangesAsync(ct);
        return Outcome.Booked;
    }

    // ---------------------------------------------------------------------------------------------------------
    // 2. transaction: the same code inside a transaction. Still BROKEN.
    //    READ COMMITTED (the default) releases the read lock as soon as the SELECT finishes, and there is
    //    no row to lock anyway: "no booking" is the absence of a row. Nothing stops the next request.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> InTransactionAsync(BookingDb db, string customer, int windowMs, CancellationToken ct)
    {
        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.ReadCommitted, ct);
        var outcome = await CheckThenInsertAsync(db, customer, windowMs, ct);
        await transaction.CommitAsync(ct);
        return outcome;
    }

    // ---------------------------------------------------------------------------------------------------------
    // 3. app-lock: only one request at a time may run check-then-insert. Works in ONE process.
    //    Run a second instance of the API and it breaks again: each process has its own SemaphoreSlim.
    // ---------------------------------------------------------------------------------------------------------
    private static readonly SemaphoreSlim Gate = new(1, 1);

    private static async Task<Outcome> WithAppLockAsync(BookingDb db, string customer, int windowMs, CancellationToken ct)
    {
        await Gate.WaitAsync(ct);
        try
        {
            return await CheckThenInsertAsync(db, customer, windowMs, ct);
        }
        finally
        {
            Gate.Release();
        }
    }

    // ---------------------------------------------------------------------------------------------------------
    // 4. unique-index: the same naive code, but the table has a UNIQUE index on SeatId. CORRECT.
    //    The race still happens in the code; the database refuses the losers. The check stays as a cheap
    //    fast path (most requests stop there), but correctness no longer depends on it.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> WithUniqueIndexAsync(BookingDb db, string customer, int windowMs, CancellationToken ct)
    {
        try
        {
            return await CheckThenInsertAsync(db, customer, windowMs, ct);
        }
        catch (DbUpdateException e) when (e.InnerException is SqlException { Number: 2601 or 2627 })
        {
            // 2601 = duplicate key in a unique index, 2627 = in a unique/primary key constraint.
            // An expected outcome, not a server error: the caller gets 409 Conflict.
            return Outcome.SeatTaken;
        }
    }

    // ---------------------------------------------------------------------------------------------------------
    // 5. seat-read-modify-write: load the seat, check BookedBy, set it, save. BROKEN, and quietly so.
    //    EF Core sends UPDATE Seats SET BookedBy = @p WHERE Id = 1: the WHERE has no "still free?" part,
    //    so every request that read "free" overwrites the previous winner. The database ends up with ONE
    //    owner and looks fine; the extra customers only exist in the 201 responses (and their emails).
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> SeatReadModifyWriteAsync(BookingDb db, string customer, int windowMs, CancellationToken ct)
    {
        var seat = await db.Seats.SingleAsync(s => s.Id == Schema.SeatId, ct); // READ
        if (seat.BookedBy is not null)
        {
            return Outcome.SeatTaken;
        }

        await WidenTheGapAsync(windowMs, ct);

        seat.BookedBy = customer;           // MODIFY (in memory)
        await db.SaveChangesAsync(ct);      // WRITE: last writer wins
        return Outcome.Booked;
    }

    // ---------------------------------------------------------------------------------------------------------
    // 6. seat-conditional-update: check and write in ONE statement. CORRECT.
    //    UPDATE Seats SET BookedBy = @customer WHERE Id = 1 AND BookedBy IS NULL
    //    SQL Server locks the row while it evaluates the WHERE, so only one UPDATE can see NULL.
    //    Rows affected = 1: you got it. 0: someone else did. There is no gap to widen.
    // ---------------------------------------------------------------------------------------------------------
    private static async Task<Outcome> SeatConditionalUpdateAsync(BookingDb db, string customer, CancellationToken ct)
    {
        var rows = await db.Seats
            .Where(s => s.Id == Schema.SeatId && s.BookedBy == null)
            .ExecuteUpdateAsync(set => set.SetProperty(s => s.BookedBy, customer), ct);

        return rows == 1 ? Outcome.Booked : Outcome.SeatTaken;
    }

    private static Task WidenTheGapAsync(int windowMs, CancellationToken ct) =>
        windowMs > 0 ? Task.Delay(windowMs, ct) : Task.CompletedTask;
}
