/*
  Exercise 6, WINDOW B: write skew
  Run the steps in NUMBER order, together with 06-write-skew-A.sql.
*/

-- Step 1 (B): reset this window's session.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
SELECT @@SPID AS ThisWindow;
-- → window A, step 2.

-- ===== Part 1 ==============================================================

-- Step 4 (B): Bob checks how many doctors are on call.
-- Predict: ____
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
SELECT COUNT(*) AS OnCall FROM dbo.Doctors WHERE OnCall = 1;
-- → window A, step 5.

-- Step 6 (B): 2 on call, so Bob signs off too.
-- Predict: waits, error, or goes through? ____
UPDATE dbo.Doctors SET OnCall = 0 WHERE Id = 2;
-- → window A, step 7.

-- Step 8 (B): commit.
COMMIT;
-- → window A, step 9.

-- ===== Part 2 ==============================================================

-- Step 10 (B): back to READ COMMITTED.
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- → window A, step 11.

-- Step 12 (B): Bob checks, with the same locking read.
-- Predict: ____
BEGIN TRANSACTION;
SELECT COUNT(*) AS OnCall FROM dbo.Doctors WITH (UPDLOCK, HOLDLOCK) WHERE OnCall = 1;
-- → window A, step 13 (leave this one running).

-- Step 14 (B): the check came back. 1 on call, so Bob must stay. End without signing off.
ROLLBACK;
SELECT * FROM dbo.Doctors;
