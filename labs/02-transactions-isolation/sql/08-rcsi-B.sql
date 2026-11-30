/*
  Exercise 8, WINDOW B: reading old versions instead of waiting
  Run the steps in NUMBER order, together with 08-rcsi-A.sql. This exercise starts in window A.
*/

-- Step 2 (B): reset this window's session.
-- If you get a connection error ("transport-level error"), that's step 1 disconnecting this window:
-- run this step again.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 3.

-- ===== Part 1 ==============================================================

-- Step 4 (B): read Alice's balance. Same query as exercise 1, step 5, which waited.
-- Predict: waits, 100, or 0? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window A, step 5.

-- Step 6 (B): read it again.
-- Predict: ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window A, step 7.

-- ===== Part 2 ==============================================================

-- Step 8 (B): change Alice's balance (auto-commits).
-- Predict: does it wait for A's SNAPSHOT transaction? ____
UPDATE dbo.Accounts SET Balance = 50 WHERE Id = 1;
-- → window A, step 9.
