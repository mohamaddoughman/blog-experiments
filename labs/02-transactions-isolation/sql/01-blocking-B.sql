/*
  Exercise 1, WINDOW B: a writer blocks a reader
  Run the steps in NUMBER order, together with 01-blocking-A.sql.
*/

-- Step 1 (B): reset this window's session (rolls back anything left from an earlier exercise).
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- Step 4 (B): read Bob's balance. A is in the middle of changing ALICE's row.
-- Predict: returns at once, or waits? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 2;

-- Step 5 (B): now read Alice's balance.
-- Predict: 100 (the old value), 0 (A's uncommitted value), or does it wait? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window A, step 6 (leave this one running: "Executing query...").
