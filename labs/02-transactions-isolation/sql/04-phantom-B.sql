/*
  Exercise 4, WINDOW B: a phantom
  Run the steps in NUMBER order, together with 04-phantom-A.sql.
*/

-- Step 1 (B): reset this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- Step 4 (B): open a new rich account.
-- Predict: does it wait? A is at REPEATABLE READ and has read the table. ____
INSERT INTO dbo.Accounts (Id, Owner, Balance) VALUES (4, 'Dan', 500);
-- → window A, step 5.

-- Step 7 (B): the same insert, now that A is at SERIALIZABLE.
-- Predict: ____
INSERT INTO dbo.Accounts (Id, Owner, Balance) VALUES (4, 'Dan', 500);
-- → window A, step 8 (leave this one running).
