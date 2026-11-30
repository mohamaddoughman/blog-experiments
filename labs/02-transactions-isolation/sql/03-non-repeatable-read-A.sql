/*
  Exercise 3, WINDOW A: a non-repeatable read
  Question: inside ONE transaction, can the same row change under me?

  Part 1 at READ COMMITTED (the default), part 2 at REPEATABLE READ.
  Run the steps in NUMBER order, together with 03-non-repeatable-read-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
EXEC dbo.ResetData;

-- ===== Part 1: READ COMMITTED ==============================================

-- Step 3 (A): start a transaction and read Alice's balance (think: "check she can afford it").
BEGIN TRANSACTION;
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window B, step 4.

-- Step 5 (A): read it again, still in the same transaction.
-- Predict: ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
COMMIT;

-- ===== Part 2: REPEATABLE READ =============================================

-- Step 6 (A): reset, switch level, read again.
EXEC dbo.ResetData;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
BEGIN TRANSACTION;
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
-- → window B, step 7.

-- Step 8 (A): B is waiting. Look at the locks.
-- Predict: which lock does THIS window still hold, although it only READ the row? ____
EXEC dbo.ShowLocks;

-- Step 9 (A): read again, then commit.
-- Predict: 100 or 50? And what happens in B at COMMIT? ____
SELECT Owner, Balance FROM dbo.Accounts WHERE Id = 1;
COMMIT;

/*
  What to notice
  - Part 1: READ COMMITTED takes the S lock only WHILE reading the row, and lets go right after.
    So B could change it in between, and the same SELECT gave two answers in one transaction.
    "Check the balance, then charge it" can charge money that's no longer there.
  - Part 2: REPEATABLE READ keeps the S lock until the transaction ends. B's update (X) waits for it.
    Both reads say 100, and B's change lands after the COMMIT.
  - The cost: readers now block writers for the whole transaction, not just one statement.
*/
