/*
  Exercise 8, WINDOW A: reading old versions instead of waiting (RCSI and SNAPSHOT)
  Question: can readers stop waiting for writers without reading dirty data?

  Exercise 1 again, after one database setting: READ_COMMITTED_SNAPSHOT (RCSI). With it on, a
  READ COMMITTED reader that hits a locked row reads the last COMMITTED version of it instead of waiting.
  SQL Server keeps those old versions in tempdb (the "version store").
  It's OFF by default on SQL Server, and ON by default on Azure SQL Database, where this blog runs.
  Part 2: SNAPSHOT isolation's answer to a lost update.

  Run the steps in NUMBER order, together with 08-rcsi-B.sql. This exercise starts in window A.
*/

-- Step 1 (A): turn RCSI on, then reset.
-- Switching it disconnects every other session in the database: window B will show a connection error
-- the next time you run something there. Just run it again; SSMS reconnects.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
ALTER DATABASE IsolationLab SET READ_COMMITTED_SNAPSHOT ON WITH ROLLBACK IMMEDIATE;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
EXEC dbo.ResetData;
SELECT name, is_read_committed_snapshot_on FROM sys.databases WHERE name = 'IsolationLab';
-- → window B, step 2.

-- ===== Part 1: exercise 1 with RCSI ========================================

-- Step 3 (A): take 100 from Alice. Don't commit.
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = 0 WHERE Id = 1;
-- → window B, step 4.

-- Step 5 (A): commit.
COMMIT;
-- → window B, step 6.

-- ===== Part 2: SNAPSHOT and a concurrent update ============================

-- Step 7 (A): reset. Start a SNAPSHOT transaction and read Alice's balance.
EXEC dbo.ResetData;
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window B, step 8.

-- Step 9 (A): read again. B has committed 50.
-- Predict: 100 or 50? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;

-- Step 10 (A): now charge Alice 10, based on what this transaction has seen.
-- Predict: ____
UPDATE dbo.Accounts SET Balance = Balance - 10 WHERE Id = 1;

-- Step 11 (A): clean up: turn RCSI off again, so exercises 1-7 behave as written if you rerun them.
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
ALTER DATABASE IsolationLab SET READ_COMMITTED_SNAPSHOT OFF WITH ROLLBACK IMMEDIATE;

/*
  What to notice
  - Part 1, step 4: no waiting, and not a dirty read either: B got 100, the last committed value.
    Exercise 1 waited for the new value; exercise 2 read the uncommitted one; RCSI reads the old one.
  - Readers don't block writers and writers don't block readers. That's why Azure SQL turns it on.
  - But "old" means a reader can act on a value that's about to change: RCSI doesn't stop lost updates
    (rerun exercise 5 part 1 with RCSI on: still 11) or write skew.
  - Part 2: SNAPSHOT shows the WHOLE transaction one frozen picture (step 9 still says 100).
    When it then tries to change a row someone else changed since that picture was taken, SQL Server
    refuses with error 3960 (update conflict) and rolls the transaction back. A lost update becomes
    an error you can retry, without the locks of REPEATABLE READ.
  - The cost: the version store in tempdb grows with long transactions and lots of updates.
*/
