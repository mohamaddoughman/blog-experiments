/*
  Exercise 5, WINDOW B: a lost update
  Run the steps in NUMBER order, together with 05-lost-update-A.sql.
*/

-- Step 1 (B): reset this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
DROP TABLE IF EXISTS #mine;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- ===== Part 1 ==============================================================

-- Step 4 (B): visitor B clicks "like" at the same moment: read the current count.
-- Predict: what does B read? ____
BEGIN TRANSACTION;
SELECT Likes INTO #mine FROM dbo.PostStats WHERE Slug = 'my-post';
SELECT Likes AS IRead FROM #mine;
-- → window A, step 5.

-- Step 6 (B): write back what I read + 1, and commit.
UPDATE dbo.PostStats SET Likes = (SELECT Likes FROM #mine) + 1 WHERE Slug = 'my-post';
COMMIT;
-- → window A, step 7.

-- ===== Part 2 ==============================================================

-- Step 9 (B): like it in one statement too.
-- Predict: does it wait? ____
BEGIN TRANSACTION;
UPDATE dbo.PostStats SET Likes = Likes + 1 WHERE Slug = 'my-post';
-- → window A, step 10 (leave this one running).

-- Step 11 (B): commit and count.
-- Predict: ____
COMMIT;
SELECT Likes FROM dbo.PostStats WHERE Slug = 'my-post';

-- ===== Part 3 ==============================================================

-- Step 12 (B): switch to REPEATABLE READ.
DROP TABLE IF EXISTS #mine;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- → window A, step 13.

-- Step 14 (B): read.
BEGIN TRANSACTION;
SELECT Likes INTO #mine FROM dbo.PostStats WHERE Slug = 'my-post';
SELECT Likes AS IRead FROM #mine;
-- → window A, step 15.

-- Step 16 (B): write back.
-- Predict: A is already waiting. What happens now? ____
UPDATE dbo.PostStats SET Likes = (SELECT Likes FROM #mine) + 1 WHERE Slug = 'my-post';
-- Within a few seconds one of the two windows shows a red error. → step 17 in the OTHER window.

-- Step 17 (A or B): in the window WITHOUT the red error, commit, then check the count.
COMMIT;
SELECT Likes FROM dbo.PostStats WHERE Slug = 'my-post';
