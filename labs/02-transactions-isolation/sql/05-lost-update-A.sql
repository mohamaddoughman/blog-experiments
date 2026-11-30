/*
  Exercise 5, WINDOW A: a lost update
  Question: two visitors like a post at the same moment. Are both likes counted?

  The post starts with 10 likes. Each window plays one visitor, and the code does what a lot of
  application code does: read the count, add 1, write it back.
  (#mine is a temp table: it keeps the value you read between steps, like a variable in C#.)

  Part 1: the bug. Part 2: the fix. Part 3: what a "stronger" isolation level does instead.
  Run the steps in NUMBER order, together with 05-lost-update-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
DROP TABLE IF EXISTS #mine;
EXEC dbo.ResetData;

-- ===== Part 1: read, add 1, write ==========================================

-- Step 3 (A): visitor A clicks "like": read the current count.
BEGIN TRANSACTION;
SELECT Likes INTO #mine FROM dbo.PostStats WHERE Slug = 'my-post';
SELECT Likes AS IRead FROM #mine;
-- → window B, step 4.

-- Step 5 (A): write back what I read + 1, and commit.
UPDATE dbo.PostStats SET Likes = (SELECT Likes FROM #mine) + 1 WHERE Slug = 'my-post';
COMMIT;
-- → window B, step 6.

-- Step 7 (A): two likes were clicked. Count them.
-- Predict: ____
SELECT Likes FROM dbo.PostStats WHERE Slug = 'my-post';

-- ===== Part 2: let the database do the +1 ==================================

-- Step 8 (A): reset, then like the post in ONE statement. Don't commit yet.
EXEC dbo.ResetData;
BEGIN TRANSACTION;
UPDATE dbo.PostStats SET Likes = Likes + 1 WHERE Slug = 'my-post';
-- → window B, step 9.

-- Step 10 (A): commit.
COMMIT;
-- → window B, step 11.

-- ===== Part 3: part 1 again, at REPEATABLE READ ============================

-- Step 13 (A): reset, switch level, read.
EXEC dbo.ResetData;
DROP TABLE IF EXISTS #mine;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
BEGIN TRANSACTION;
SELECT Likes INTO #mine FROM dbo.PostStats WHERE Slug = 'my-post';
SELECT Likes AS IRead FROM #mine;
-- → window B, step 14.

-- Step 15 (A): write back.
-- Predict: ____
UPDATE dbo.PostStats SET Likes = (SELECT Likes FROM #mine) + 1 WHERE Slug = 'my-post';
-- → window B, step 16 (leave this one running).

-- Step 17 (A or B): in the window WITHOUT the red error, commit, then check the count.
COMMIT;
SELECT Likes FROM dbo.PostStats WHERE Slug = 'my-post';

/*
  What to notice
  - Part 1: 11, not 12. Both visitors read 10 and both wrote 11. No error, no warning: one like is gone.
    B's read at step 4 was correct at that moment; the value just went stale before B wrote it.
    This is a LOST UPDATE, and READ COMMITTED doesn't prevent it.
  - Part 2: 12. "Likes = Likes + 1" reads and writes in one statement, under the row's X lock, so the
    second update waits and then adds 1 to the NEW value. This is how this blog's like counter works.
  - Part 3: a DEADLOCK (error 1205). Both windows hold an S lock on the row (REPEATABLE READ keeps it),
    and both want an X lock to write: each waits for the other, forever. SQL Server picks a victim and
    rolls its transaction back.
    So a stronger level didn't fix the bug, it turned silent data loss into an error. Better than losing
    the like (the application can retry), but the real fix is part 2.

  Try changing
  - Another fix that keeps "read, then write": read with an update lock, so the second reader waits
    at the READ instead of at the write:
      SELECT Likes INTO #mine FROM dbo.PostStats WITH (UPDLOCK) WHERE Slug = 'my-post';
    Run part 1 with that line in both windows. B's step 4 waits; after A commits it reads 11 and writes 12.
*/
