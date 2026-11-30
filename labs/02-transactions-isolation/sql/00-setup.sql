/*
  Setup: creates the IsolationLab database. Run once (a second or two).
  Running it again deletes the database and starts from scratch.

  It's a separate database from IndexLab on purpose: exercise 8 changes a database-wide setting.

  What you get:
    dbo.Accounts     three bank accounts (exercises 1-4, 7, 8)
    dbo.Doctors      two doctors on call (exercise 6)
    dbo.PostStats    one post with a like counter (exercise 5)
    dbo.ResetData    puts every table back to its starting rows; each exercise calls it first
    dbo.ShowLocks    shows the locks every session holds or waits for in this database, and who blocks whom
*/
SET NOCOUNT ON;
USE master;
GO

IF DB_ID('IsolationLab') IS NOT NULL
BEGIN
    ALTER DATABASE IsolationLab SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE IsolationLab;
END
GO

CREATE DATABASE IsolationLab;
GO
ALTER DATABASE IsolationLab SET RECOVERY SIMPLE;
-- Allows SET TRANSACTION ISOLATION LEVEL SNAPSHOT (exercises 6 and 8). It changes nothing for the other levels.
ALTER DATABASE IsolationLab SET ALLOW_SNAPSHOT_ISOLATION ON;
-- The default for SQL Server, written out because exercise 8 turns it ON (the default on Azure SQL).
ALTER DATABASE IsolationLab SET READ_COMMITTED_SNAPSHOT OFF;
-- Query Store records plans in the background and takes its own locks; off, so ShowLocks shows only yours.
ALTER DATABASE IsolationLab SET QUERY_STORE = OFF;
GO

USE IsolationLab;
GO

CREATE TABLE dbo.Accounts
(
    Id      int           NOT NULL CONSTRAINT PK_Accounts PRIMARY KEY CLUSTERED,
    Owner   varchar(20)   NOT NULL,
    Balance decimal(10,2) NOT NULL
);

CREATE TABLE dbo.Doctors
(
    Id     int         NOT NULL CONSTRAINT PK_Doctors PRIMARY KEY CLUSTERED,
    Name   varchar(20) NOT NULL,
    OnCall bit         NOT NULL
);

CREATE TABLE dbo.PostStats
(
    Slug  varchar(100) NOT NULL CONSTRAINT PK_PostStats PRIMARY KEY CLUSTERED,
    Likes int          NOT NULL
);
GO

CREATE OR ALTER PROCEDURE dbo.ResetData
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM dbo.Accounts;
    INSERT INTO dbo.Accounts (Id, Owner, Balance) VALUES (1, 'Alice', 100), (2, 'Bob', 100), (3, 'Carol', 300);

    DELETE FROM dbo.Doctors;
    INSERT INTO dbo.Doctors (Id, Name, OnCall) VALUES (1, 'Alice', 1), (2, 'Bob', 1);

    DELETE FROM dbo.PostStats;
    INSERT INTO dbo.PostStats (Slug, Likes) VALUES ('my-post', 10);
END
GO

-- Run it from either window while the other one is waiting.
CREATE OR ALTER PROCEDURE dbo.ShowLocks
AS
BEGIN
    SET NOCOUNT ON;

    -- Every lock held (GRANT) or waited for (WAIT) in this database, except the shared lock each
    -- session holds on the database itself just by being connected.
    SELECT
        l.request_session_id                     AS [Session],
        CASE WHEN l.request_session_id = @@SPID THEN 'this window' ELSE 'other window' END AS [Who],
        l.resource_type                          AS [Resource],
        COALESCE(OBJECT_NAME(p.object_id), OBJECT_NAME(l.resource_associated_entity_id)) AS [Table],
        i.name                                   AS [Index],
        RTRIM(l.resource_description)            AS [Which],
        l.request_mode                           AS [Mode],
        l.request_status                         AS [Status]
    FROM sys.dm_tran_locks AS l
    LEFT JOIN sys.partitions AS p
        ON p.hobt_id = l.resource_associated_entity_id
       AND l.resource_type IN ('KEY', 'PAGE', 'RID', 'HOBT')
    LEFT JOIN sys.indexes AS i
        ON i.object_id = p.object_id AND i.index_id = p.index_id
    WHERE l.resource_database_id = DB_ID()
      AND l.resource_type IN ('OBJECT', 'PAGE', 'KEY', 'RID')
      AND COALESCE(p.object_id, l.resource_associated_entity_id) IN (SELECT object_id FROM sys.tables WHERE is_ms_shipped = 0)
    ORDER BY [Session], l.request_status, [Resource];

    -- Who is waiting for whom.
    SELECT
        r.session_id          AS [Waiting session],
        r.blocking_session_id AS [Blocked by],
        r.wait_type           AS [Waiting for],
        r.wait_time / 1000    AS [Seconds]
    FROM sys.dm_exec_requests AS r
    WHERE r.blocking_session_id <> 0;
END
GO

EXEC dbo.ResetData;

SELECT * FROM dbo.Accounts;
SELECT * FROM dbo.Doctors;
SELECT * FROM dbo.PostStats;
