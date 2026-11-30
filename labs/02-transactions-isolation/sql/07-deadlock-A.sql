/*
  Exercise 7, WINDOW A: a deadlock
  Question: what happens when two transactions each wait for the other?

  A moves 10 from Alice to Bob. At the same time, B moves 10 from Bob to Alice.
  Part 1: each transfer updates its SENDER first. Part 2: both update the lower Id first.
  Run the steps in NUMBER order, together with 07-deadlock-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
EXEC dbo.ResetData;

-- ===== Part 1: each transfer locks its sender first ========================

-- Step 3 (A): take 10 from Alice (row 1).
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = Balance - 10 WHERE Id = 1;
-- → window B, step 4.

-- Step 5 (A): give 10 to Bob (row 2). B holds row 2.
-- Predict: ____
UPDATE dbo.Accounts SET Balance = Balance + 10 WHERE Id = 2;
-- → window B, step 6 (leave this one running).

-- Step 7 (A or B): in the window WITHOUT the red error, commit. Then look at the balances.
-- Predict: which transfer happened? ____
COMMIT;
SELECT * FROM dbo.Accounts;

-- ===== Part 2: both transfers lock the lower Id first ======================

-- Step 8 (A): reset. A's transfer: Alice (1) first, as before.
IF @@TRANCOUNT > 0 ROLLBACK;
EXEC dbo.ResetData;
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = Balance - 10 WHERE Id = 1;
-- → window B, step 9.

-- Step 10 (A): give 10 to Bob, and commit.
UPDATE dbo.Accounts SET Balance = Balance + 10 WHERE Id = 2;
COMMIT;
-- → window B, step 11.

/*
  What to notice
  - Part 1: A holds row 1 and waits for row 2; B holds row 2 and waits for row 1. Neither can ever
    continue. SQL Server checks for these cycles every few seconds, picks a victim (the cheaper one
    to roll back), and ends it with error 1205. The other transaction carries on.
  - The victim's whole transaction is rolled back: its first update is undone too. Nothing half-done.
  - Part 2: same two transfers, but both lock row 1 first. B waits at its FIRST update, while holding
    nothing, so there's no cycle: it just runs after A. Same order everywhere = no deadlock between them.
  - Deadlocks can't always be designed away, so code that writes in transactions should retry on 1205.
    EF Core's SQL Server retry strategy (EnableRetryOnFailure) treats it as transient.
*/
