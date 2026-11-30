/*
  Exercise 1, WINDOW A: a writer blocks a reader
  Question: what does another session see while I'm changing a row?

  Open 01-blocking-B.sql in a second window, side by side with this one.
  Run the steps in NUMBER order, switching windows when the step is in the other file.
  Select only that step's lines and press F5.
*/

-- Step 2 (A): reset the data and this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;   -- the default
EXEC dbo.ResetData;
SELECT @@SPID AS ThisWindow, * FROM dbo.Accounts;

-- Step 3 (A): take 100 from Alice, but DON'T commit yet.
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = 0 WHERE Id = 1;
-- → window B, step 4.

-- Step 6 (A): window B is still spinning. Look at the locks.
-- Predict: which lock does THIS window hold on Alice's row? What is B waiting for? ____
EXEC dbo.ShowLocks;

-- Step 7 (A): commit.
-- Predict: what happens in window B the moment you run this? ____
COMMIT;
-- → look at window B.

/*
  What to notice
  - Step 4: Bob's row came back at once. SQL Server locks ROWS, not the whole table.
  - Step 5: Alice's row waited. A changed row holds an X (exclusive) lock until COMMIT or ROLLBACK,
    and READ COMMITTED needs an S (shared) lock to read a row. S and X don't mix, so B waits.
  - ShowLocks: A holds X on one KEY of PK_Accounts (+ "intent" locks IX on the page and the table, which
    just say "something below me is locked"). B's S request on the same KEY has Status WAIT.
  - Step 7: B got 0, the committed value. It never saw a half-done change, and it never saw the old 100
    either: it waited for the truth.
  - The cost of this safety: a slow transaction makes every reader of its rows wait.

  Try changing
  - In step 5, read the whole table instead: SELECT SUM(Balance) FROM dbo.Accounts;
    It waits too: a scan has to read Alice's row on the way.
*/
