/*
  Setup: creates the IndexLab database with 1,000,000 generated orders.
  Run once (about 10-30 seconds). Running it again deletes the database and starts from scratch.

  What you get:
    dbo.Orders       1M orders, clustered on Id (the primary key)
    dbo.OrdersHeap   the same rows with no index at all (a heap)
    dbo.ResetIndexes drops every index the rounds create, so each round starts clean
    dbo.ShowIndexes  shows each index: levels of the tree, leaf pages, rows, how full the pages are

  The data (deterministic: same rows on every machine):
    CustomerId 1         20,000 orders  (a huge customer)
    CustomerId 2          5,000 orders
    CustomerId 3          1,000 orders
    CustomerId 4            100 orders
    everyone else        about 10 orders each (CustomerId 10 to 100,009, e.g. 42)
    OrderDate            spread evenly from 2020-01-01 to late 2026
    Status               85% Shipped, 10% Pending, 5% Cancelled
*/
SET NOCOUNT ON;
USE master;
GO

IF DB_ID('IndexLab') IS NOT NULL
BEGIN
    ALTER DATABASE IndexLab SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE IndexLab;
END
GO

CREATE DATABASE IndexLab;
GO
ALTER DATABASE IndexLab SET RECOVERY SIMPLE;
GO

USE IndexLab;
GO

-- One CPU core per query, in this database only. Keeps the plans simple: no "Parallelism" operators,
-- and every machine makes the same choices. (Real servers usually allow parallel plans.)
ALTER DATABASE SCOPED CONFIGURATION SET MAXDOP = 1;
GO

CREATE TABLE dbo.Orders
(
    Id         int           NOT NULL,
    CustomerId int           NOT NULL,
    OrderDate  datetime2     NOT NULL,
    Status     varchar(20)   NOT NULL,
    Total      decimal(10,2) NOT NULL,
    Filler     char(40)      NOT NULL, -- stands in for the other columns a real order has (address, notes...)
    CONSTRAINT PK_Orders PRIMARY KEY CLUSTERED (Id)
);
GO

INSERT INTO dbo.Orders WITH (TABLOCK) (Id, CustomerId, OrderDate, Status, Total, Filler)
SELECT
    n,
    CASE -- see the customer sizes in the comment at the top
        WHEN n % 50    = 0 THEN 1
        WHEN n % 200   = 1 THEN 2
        WHEN n % 1000  = 3 THEN 3
        WHEN n % 10000 = 7 THEN 4
        ELSE 10 + CAST((CAST(n AS bigint) * 7919) % 100000 AS int)
    END,
    DATEADD(SECOND, CAST((CAST(n AS bigint) * 2654435761) % 220000000 AS int), CAST('2020-01-01' AS datetime2)),
    CASE
        WHEN n % 20 = 0 THEN 'Cancelled'
        WHEN n % 10 = 1 THEN 'Pending'
        ELSE 'Shipped'
    END,
    CAST((CAST(n AS bigint) * 7) % 100000 AS decimal(10,2)) / 100,
    'x'
FROM (SELECT value AS n FROM GENERATE_SERIES(1, 1000000)) AS s;
GO

-- Same rows, no clustered index: a heap.
SELECT * INTO dbo.OrdersHeap FROM dbo.Orders;
GO

-- Drops every nonclustered index on the two Orders tables (keeps PK_Orders).
CREATE OR ALTER PROCEDURE dbo.ResetIndexes
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql nvarchar(max) = N'';

    SELECT @sql += N'DROP INDEX ' + QUOTENAME(i.name) + N' ON dbo.' + QUOTENAME(t.name) + N';'
    FROM sys.indexes AS i
    JOIN sys.tables AS t ON t.object_id = i.object_id
    WHERE i.type = 2                -- nonclustered
      AND i.is_primary_key = 0
      AND t.name IN (N'Orders', N'OrdersHeap');

    EXEC sys.sp_executesql @sql;
END
GO

-- One row per index: how deep the tree is, how many leaf pages, how full they are.
CREATE OR ALTER PROCEDURE dbo.ShowIndexes
    @Table sysname = N'Orders'
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        ISNULL(i.name, N'(heap)')  AS [Index],
        i.type_desc                AS [Type],
        MAX(ps.index_level) + 1    AS [Levels],
        SUM(CASE WHEN ps.index_level = 0 THEN ps.page_count END)   AS [LeafPages],
        SUM(CASE WHEN ps.index_level = 0 THEN ps.record_count END) AS [LeafRows],
        CAST(MAX(CASE WHEN ps.index_level = 0 THEN ps.avg_page_space_used_in_percent END) AS decimal(5,1)) AS [LeafPagesFullPct]
    FROM sys.dm_db_index_physical_stats(DB_ID(), OBJECT_ID(@Table), NULL, NULL, 'DETAILED') AS ps
    JOIN sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
    GROUP BY i.index_id, i.name, i.type_desc
    ORDER BY i.index_id;
END
GO

-- Check: 1,000,000 rows in each table, and the shape of the data.
SELECT (SELECT COUNT(*) FROM dbo.Orders) AS Orders, (SELECT COUNT(*) FROM dbo.OrdersHeap) AS OrdersHeap;

SELECT CustomerId, COUNT(*) AS Orders
FROM dbo.Orders
WHERE CustomerId IN (1, 2, 3, 4, 42)
GROUP BY CustomerId
ORDER BY CustomerId;

EXEC dbo.ShowIndexes N'Orders';
EXEC dbo.ShowIndexes N'OrdersHeap';
