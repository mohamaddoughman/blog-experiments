using LockLab;
using Microsoft.EntityFrameworkCore;
using StackExchange.Redis;

DotEnv.Load();

var builder = WebApplication.CreateBuilder(args);
var sql = Schema.SqlConnectionString(builder.Configuration);

builder.Services.AddDbContext<BookingDb>(options => options.UseSqlServer(sql));
builder.Services.AddDbContext<VersionedDb>(options => options.UseSqlServer(sql));
builder.Services.AddSingleton<IConnectionMultiplexer>(
    await ConnectionMultiplexer.ConnectAsync(Schema.RedisConnectionString(builder.Configuration)));
builder.Services.AddProblemDetails();

var app = builder.Build();
app.UseExceptionHandler();

await Schema.CreateDatabaseAsync(sql);

// One free seat again, and no leftover Redis lock. k6 calls this before each run.
app.MapPost("/reset", async (BookingDb db, IConnectionMultiplexer redis, CancellationToken ct) =>
{
    await Schema.ResetAsync(db, ct);
    await redis.GetDatabase().KeyDeleteAsync($"lock:seat:{Schema.SeatId}");
    return Results.NoContent();
});

// Try to book seat 12A. 201 = "you got it", 409 = "already taken".
app.MapPost("/book", async (
    string variant, string customer, int? workMs, int? lockTtlMs, int? pollMs, IServiceProvider services,
    CancellationToken ct) =>
{
    if (!Variants.Names.Contains(variant))
    {
        return Results.Problem($"Unknown variant. Use one of: {string.Join(", ", Variants.Names)}.", statusCode: 400);
    }

    var settings = new Settings(WorkMs: workMs ?? 0, LockTtlMs: lockTtlMs ?? 10_000, PollMs: Math.Max(1, pollMs ?? 10));
    var outcome = await Variants.RunAsync(variant, services, customer, settings, ct);
    return outcome == Outcome.Booked
        ? Results.Created($"/seats/{Schema.SeatLabel}", new { seat = Schema.SeatLabel, customer })
        : Results.Problem($"Seat {Schema.SeatLabel} is already taken.", statusCode: 409);
});

// Who owns the seat after the run.
app.MapGet("/report", async (BookingDb db, CancellationToken ct) =>
{
    var seat = await db.Seats.AsNoTracking().SingleAsync(s => s.Id == Schema.SeatId, ct);
    return Results.Ok(new { seat = seat.Label, seatOwner = seat.BookedBy });
});

await app.RunAsync();
