/*
  Exercise 4, WINDOW A: a phantom
  Question: REPEATABLE READ locks the rows I read. What about rows that don't exist yet?

  Accounts: Alice 100, Bob 100, Carol 300. The query counts "rich" accounts: Balance >= 200.
  Part 1 at REPEATABLE READ, part 2 at SERIALIZABLE.
  Run the steps in NUMBER order, together with 04-phantom-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
EXEC dbo.ResetData;

-- ===== Part 1: REPEATABLE READ =============================================

-- Step 3 (A): count the rich accounts.
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
BEGIN TRANSACTION;
SELECT COUNT(*) AS RichAccounts FROM dbo.Accounts WHERE Balance >= 200;
-- → window B, step 4.

-- Step 5 (A): count again, same transaction.
-- Predict: ____
SELECT COUNT(*) AS RichAccounts FROM dbo.Accounts WHERE Balance >= 200;
COMMIT;

-- ===== Part 2: SERIALIZABLE ================================================

-- Step 6 (A): reset and count, at SERIALIZABLE.
EXEC dbo.ResetData;
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
BEGIN TRANSACTION;
SELECT COUNT(*) AS RichAccounts FROM dbo.Accounts WHERE Balance >= 200;
-- → window B, step 7.

-- Step 8 (A): B is waiting. Look at the locks: the Mode column is new.
-- Predict: how many keys are locked, for a query that matched ONE row? ____
EXEC dbo.ShowLocks;

-- Step 9 (A): count again, then commit.
SELECT COUNT(*) AS RichAccounts FROM dbo.Accounts WHERE Balance >= 200;
COMMIT;

/*
  What to notice
  - Part 1: the count went from 1 to 2. Dan didn't exist at the first read, so there was no row to lock:
    REPEATABLE READ protects rows you've read, not the GAPS where new rows can appear. That's a phantom.
  - Part 2: SERIALIZABLE locks RANGES (RangeS-S): "nothing new may enter what I read".
    B's insert waits for a RangeI-N (insert into a range) lock.
  - Step 8: every key of the table is range-locked, plus (ffffffffffff), which means "up to infinity".
    There's no index on Balance, so the query had to SCAN the whole clustered index, and it locked
    everything it scanned.

  Try changing (back to the indexes topic)
  - Run part 2 again, but in step 7 insert a POOR account: VALUES (5, 'Eve', 50). Eve doesn't match
    Balance >= 200. Does she wait? (Yes: the whole table is locked.)
  - Now add an index and repeat with Eve:
      CREATE INDEX IX_Accounts_Balance ON dbo.Accounts (Balance);
    This time Eve goes straight in, and Dan (500) still waits: only the range >= 200 is locked, on the
    new index. Clean up afterwards: DROP INDEX IX_Accounts_Balance ON dbo.Accounts;
    The right index doesn't just make queries faster; it makes them lock less.
*/
