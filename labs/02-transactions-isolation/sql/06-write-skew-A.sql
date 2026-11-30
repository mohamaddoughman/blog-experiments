/*
  Exercise 6, WINDOW A: write skew
  Question: two transactions each check a rule, each pass, each change a DIFFERENT row. Is the rule safe?

  The rule: at least one doctor must stay on call. Alice and Bob are both on call, and both want to
  go home. Each doctor checks "is someone else still on call?", then signs off.
  Part 1 at SNAPSHOT (each transaction reads a frozen picture of the data). Part 2: the fix.
  Run the steps in NUMBER order, together with 06-write-skew-B.sql.
*/

-- Step 2 (A): reset.
USE IsolationLab;
IF @@TRANCOUNT > 0 ROLLBACK;
EXEC dbo.ResetData;
SELECT * FROM dbo.Doctors;

-- ===== Part 1: SNAPSHOT ====================================================

-- Step 3 (A): Alice checks how many doctors are on call.
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
SELECT COUNT(*) AS OnCall FROM dbo.Doctors WHERE OnCall = 1;
-- → window B, step 4.

-- Step 5 (A): 2 on call, so Alice signs off.
UPDATE dbo.Doctors SET OnCall = 0 WHERE Id = 1;
-- → window B, step 6.

-- Step 7 (A): commit.
COMMIT;
-- → window B, step 8.

-- Step 9 (A): who is on call now?
-- Predict: ____
SELECT * FROM dbo.Doctors;

-- ===== Part 2: lock what you checked =======================================

-- Step 11 (A): reset. Alice checks again, this time locking what she reads.
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
EXEC dbo.ResetData;
BEGIN TRANSACTION;
SELECT COUNT(*) AS OnCall FROM dbo.Doctors WITH (UPDLOCK, HOLDLOCK) WHERE OnCall = 1;
-- → window B, step 12.

-- Step 13 (A): sign off and commit.
UPDATE dbo.Doctors SET OnCall = 0 WHERE Id = 1;
COMMIT;
-- → window B, step 14.

/*
  What to notice
  - Part 1: nobody is on call. Each check was correct when it ran, and the two updates touched
    different rows, so there was nothing to conflict on: no waiting, no error. The rule was broken
    by the COMBINATION. That's write skew, and SNAPSHOT doesn't catch it.
  - Real cases: booking the last seat or meeting room, "a username must be unique" checked in code,
    an account limit spread over several rows.
  - Part 2: UPDLOCK takes an update lock on what the check reads, and HOLDLOCK keeps it (and the range)
    until COMMIT. Bob's check has to wait for Alice to finish, and then sees the truth: 1 on call.
  - Simpler when it fits: put the rule IN the database (a constraint, a unique index), so it's checked
    in the same place the data changes.

  Try changing
  - Part 1 at SERIALIZABLE instead of SNAPSHOT (both windows). It doesn't let the rule break either:
    the two checks share their range locks, both updates wait for each other, and one is killed as a
    deadlock victim (like exercise 5, part 3).
*/
