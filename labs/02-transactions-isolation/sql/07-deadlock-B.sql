/*
  Exercise 7, WINDOW B: a deadlock
  Run the steps in NUMBER order, together with 07-deadlock-A.sql.
*/

-- Step 1 (B): reset this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- ===== Part 1 ==============================================================

-- Step 4 (B): take 10 from Bob (row 2).
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = Balance - 10 WHERE Id = 2;
-- → window A, step 5.

-- Step 6 (B): give 10 to Alice (row 1). A holds row 1, and A is waiting for row 2.
-- Predict: ____
UPDATE dbo.Accounts SET Balance = Balance + 10 WHERE Id = 1;
-- Within about 5 seconds, one window shows error 1205. → step 7 in the OTHER window.

-- Step 7 (A or B): in the window WITHOUT the red error, commit. Then look at the balances.
COMMIT;
SELECT * FROM dbo.Accounts;

-- ===== Part 2 ==============================================================

-- Step 9 (B): B's transfer, but locking the lower Id first: give to Alice (1), then take from Bob (2).
-- Predict: ____
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = Balance + 10 WHERE Id = 1;
-- → window A, step 10 (leave this one running).

-- Step 11 (B): finish the transfer.
UPDATE dbo.Accounts SET Balance = Balance - 10 WHERE Id = 2;
COMMIT;
SELECT * FROM dbo.Accounts;
