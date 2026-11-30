/*
  Exercise 2, WINDOW B: a dirty read
  Run the steps in NUMBER order, together with 02-dirty-read-A.sql.
*/

-- Step 1 (B): reset this window's session, then switch to READ UNCOMMITTED.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- Step 4 (B): read Alice's balance while A's change is not committed.
-- Predict: waits (like exercise 1), or returns? If it returns: 100 or 0? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window A, step 5.

-- Step 6 (B): read it again.
-- Predict: ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;

-- Step 7 (B): the same dirty read, written the way it usually appears in code.
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT Owner, Balance FROM dbo.Accounts WITH (NOLOCK) WHERE Id = 1;
