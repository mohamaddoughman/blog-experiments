/*
  Exercise 3, WINDOW B: a non-repeatable read
  Run the steps in NUMBER order, together with 03-non-repeatable-read-A.sql.
*/

-- Step 1 (B): reset this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- Step 4 (B): change Alice's balance (auto-commits: no BEGIN TRANSACTION).
-- Predict: does it wait for A's open transaction? ____
UPDATE dbo.Accounts SET Balance = 50 WHERE Id = 1;
-- → window A, step 5.

-- Step 7 (B): the same update, now that A is at REPEATABLE READ.
-- Predict: ____
UPDATE dbo.Accounts SET Balance = 50 WHERE Id = 1;
-- → window A, step 8 (leave this one running).
