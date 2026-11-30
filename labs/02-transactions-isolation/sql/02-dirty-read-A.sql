/*
  Exercise 2, WINDOW A: a dirty read
  Question: what if the reader doesn't wait?

  Same setup as exercise 1, but window B reads with READ UNCOMMITTED: the level behind WITH (NOLOCK),
  often added to queries "to make them faster".
  Run the steps in NUMBER order, together with 02-dirty-read-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
EXEC dbo.ResetData;
SELECT * FROM dbo.Accounts;

-- Step 3 (A): start a transfer: take 100 from Alice. Not committed.
BEGIN TRANSACTION;
UPDATE dbo.Accounts SET Balance = Balance - 100 WHERE Id = 1;
-- → window B, step 4.

-- Step 5 (A): the transfer fails (say, Bob's account is closed). Undo it.
ROLLBACK;
-- → window B, step 6.

/*
  What to notice
  - Step 4: no waiting. B read Alice's balance as 0, a value that was never committed.
  - Step 6: after the rollback it's 100 again. Alice never had 0, but B saw it, and could have acted on it:
    shown "insufficient funds", sent an email, written it into a report.
  - READ UNCOMMITTED doesn't ask for S locks, so it ignores X locks. Fast, and wrong.
  - WITH (NOLOCK) on a table is the same thing for that one table. Under load it can also return a row
    twice or skip it entirely, if the row moves while being read.
*/
