using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace LockLab;

/// <summary>One seat. <see cref="BookedBy"/> is null while it's free. <see cref="Version"/> is a SQL Server
/// rowversion: the database changes it on every update of the row.</summary>
public sealed class Seat
{
    public int Id { get; set; }
    public required string Label { get; set; }
    public string? BookedBy { get; set; }
    public byte[] Version { get; set; } = [];
}

/// <summary>The plain model: EF Core ignores <see cref="Seat.Version"/>, so saves never check it.</summary>
public sealed class BookingDb(DbContextOptions<BookingDb> options) : DbContext(options)
{
    public DbSet<Seat> Seats => Set<Seat>();

    protected override void OnModelCreating(ModelBuilder modelBuilder) =>
        modelBuilder.Entity<Seat>().Ignore(s => s.Version);
}

/// <summary>
/// The optimistic model: the same table, but <see cref="Seat.Version"/> is a concurrency token. Every UPDATE then
/// ends with "AND Version = @versionIRead", and 0 rows changed throws DbUpdateConcurrencyException.
/// A separate DbContext, so the other variants stay exactly as they'd be without it.
/// </summary>
public sealed class VersionedDb(DbContextOptions<VersionedDb> options) : DbContext(options)
{
    public DbSet<Seat> Seats => Set<Seat>();

    protected override void OnModelCreating(ModelBuilder modelBuilder) =>
        modelBuilder.Entity<Seat>().Property(s => s.Version).IsRowVersion();
}

public static class Schema
{
    public const int SeatId = 1;
    public const string SeatLabel = "12A";

    private const string DatabaseName = "LockLab";

    public static string SqlConnectionString(IConfiguration configuration)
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

    public static string RedisConnectionString(IConfiguration configuration) =>
        (configuration.GetConnectionString("Redis")
            ?? throw new InvalidOperationException("ConnectionStrings__Redis is not set (see .env.example)."))
        .Replace("localhost", "127.0.0.1", StringComparison.OrdinalIgnoreCase); // same IPv4 reason as above

    public static async Task CreateDatabaseAsync(string connectionString)
    {
        var master = new SqlConnectionStringBuilder(connectionString) { InitialCatalog = "master" }.ConnectionString;
        await using var connection = new SqlConnection(master);
        await connection.OpenAsync();
        await using var command = connection.CreateCommand();
        command.CommandText = $"IF DB_ID('{DatabaseName}') IS NULL CREATE DATABASE [{DatabaseName}];";
        await command.ExecuteNonQueryAsync();
    }

    /// <summary>Drops and recreates the seat, free.</summary>
    public static Task ResetAsync(BookingDb db, CancellationToken ct) =>
        db.Database.ExecuteSqlRawAsync(
            """
            DROP TABLE IF EXISTS dbo.Seats;

            CREATE TABLE dbo.Seats (
                Id       INT          NOT NULL PRIMARY KEY,
                Label    NVARCHAR(10) NOT NULL,
                BookedBy NVARCHAR(50) NULL,          -- NULL = free
                Version  ROWVERSION   NOT NULL       -- changes on every update (used by "optimistic")
            );

            INSERT dbo.Seats (Id, Label, BookedBy) VALUES (1, N'12A', NULL);
            """,
            ct);
}
