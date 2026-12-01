using Microsoft.EntityFrameworkCore;
using RaceLab;

DotEnv.Load();

var builder = WebApplication.CreateBuilder(args);
var connectionString = Schema.ConnectionString(builder.Configuration);

builder.Services.AddDbContext<BookingDb>(options => options.UseSqlServer(connectionString));
builder.Services.AddProblemDetails();

var app = builder.Build();
app.UseExceptionHandler();

await Schema.CreateDatabaseAsync(connectionString);

// Recreate the tables with one free seat. k6 calls this once before each run.
app.MapPost("/reset", async (string variant, BookingDb db, CancellationToken ct) =>
{
    if (!Variants.Names.Contains(variant))
    {
        return Results.Problem($"Unknown variant. Use one of: {string.Join(", ", Variants.Names)}.", statusCode: 400);
    }

    await Schema.ResetAsync(db, uniqueIndex: variant == "unique-index", ct);
    return Results.NoContent();
});

// Try to book seat 12A. 201 = "you got it", 409 = "already taken".
app.MapPost("/book", async (string variant, string customer, int? windowMs, BookingDb db, CancellationToken ct) =>
{
    if (!Variants.Names.Contains(variant))
    {
        return Results.Problem($"Unknown variant. Use one of: {string.Join(", ", Variants.Names)}.", statusCode: 400);
    }

    var outcome = await Variants.RunAsync(variant, db, customer, windowMs ?? 0, ct);
    return outcome == Outcome.Booked
        ? Results.Created($"/seats/{Schema.SeatLabel}", new { seat = Schema.SeatLabel, customer })
        : Results.Problem($"Seat {Schema.SeatLabel} is already taken.", statusCode: 409);
});

// What the database says after the run.
app.MapGet("/report", async (BookingDb db, CancellationToken ct) =>
{
    var bookingRows = await db.Bookings.CountAsync(b => b.SeatId == Schema.SeatId, ct);
    var seat = await db.Seats.AsNoTracking().SingleAsync(s => s.Id == Schema.SeatId, ct);
    return Results.Ok(new { seat = seat.Label, bookingRows, seatOwner = seat.BookedBy });
});

await app.RunAsync();
