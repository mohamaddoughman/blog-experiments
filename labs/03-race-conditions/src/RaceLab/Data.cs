using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace RaceLab;

/// <summary>One seat for one show. <see cref="BookedBy"/> is null while the seat is free.</summary>
public sealed class Seat
{
    public int Id { get; set; }
    public required string Label { get; set; }
    public string? BookedBy { get; set; }
}

/// <summary>A booking row: "this customer has this seat". Only the unique-index variant forbids two rows per seat.</summary>
public sealed class Booking
{
    public int Id { get; set; }
    public int SeatId { get; set; }
    public required string Customer { get; set; }
    public DateTime CreatedAt { get; set; }
}

public sealed class BookingDb(DbContextOptions<BookingDb> options) : DbContext(options)
{
    public DbSet<Seat> Seats => Set<Seat>();
    public DbSet<Booking> Bookings => Set<Booking>();
}

/// <summary>
/// Creates the database and recreates the tables before each run.
/// The schema is plain SQL on purpose: the only difference between the broken and the fixed
/// "booking rows" design is one word, UNIQUE, and it should be easy to see.
/// </summary>
public static class Schema
{
    public const int SeatId = 1;
    public const string SeatLabel = "12A";

    private const string DatabaseName = "RaceLab";

    public static string ConnectionString(IConfiguration configuration)
    {
        var baseConnection = configuration.GetConnectionString("Sql")
            ?? throw new InvalidOperationException(
                "ConnectionStrings__Sql is not set. Copy .env.example to .env at the repo root (see the root README).");

        var builder = new SqlConnectionStringBuilder(baseConnection) { InitialCatalog = DatabaseName };

        // docker-compose publishes SQL Server on 127.0.0.1 only. On Windows "localhost" resolves to ::1 (IPv6)
        // first, and SqlClient times out there instead of falling back, so use the IPv4 address directly.
        builder.DataSource = builder.DataSource.Replace("localhost", "127.0.0.1", StringComparison.OrdinalIgnoreCase);
        return builder.ConnectionString;
    }

    public static async Task CreateDatabaseAsync(string connectionString)
    {
        var master = new SqlConnectionStringBuilder(connectionString) { InitialCatalog = "master" }.ConnectionString;
        await using var connection = new SqlConnection(master);
        await connection.OpenAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = $"IF DB_ID('{DatabaseName}') IS NULL CREATE DATABASE [{DatabaseName}];";
        await command.ExecuteNonQueryAsync();
    }

    /// <summary>Drops and recreates both tables with one free seat. Only "unique-index" gets a UNIQUE index.</summary>
    public static async Task ResetAsync(BookingDb db, bool uniqueIndex, CancellationToken ct)
    {
        await db.Database.ExecuteSqlRawAsync(
            """
            DROP TABLE IF EXISTS dbo.Bookings;
            DROP TABLE IF EXISTS dbo.Seats;

            CREATE TABLE dbo.Seats (
                Id       INT          NOT NULL PRIMARY KEY,
                Label    NVARCHAR(10) NOT NULL,
                BookedBy NVARCHAR(50) NULL           -- NULL = free
            );

            CREATE TABLE dbo.Bookings (
                Id        INT IDENTITY NOT NULL PRIMARY KEY,
                SeatId    INT          NOT NULL REFERENCES dbo.Seats (Id),
                Customer  NVARCHAR(50) NOT NULL,
                CreatedAt DATETIME2    NOT NULL
            );

            INSERT dbo.Seats (Id, Label, BookedBy) VALUES (1, N'12A', NULL);
            """,
            ct);

        // Both variants have an index on SeatId, so the "is it taken?" check is a fast seek either way.
        // The only difference is the word UNIQUE: with it, the database itself refuses a second booking.
        var index = uniqueIndex
            ? "CREATE UNIQUE INDEX UX_Bookings_SeatId ON dbo.Bookings (SeatId);"
            : "CREATE INDEX IX_Bookings_SeatId ON dbo.Bookings (SeatId);";
        await db.Database.ExecuteSqlRawAsync(index, ct);
    }
}
