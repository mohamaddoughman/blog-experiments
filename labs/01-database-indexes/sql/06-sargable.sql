/*
  Round 6: a function on the column
  Question: why does YEAR(OrderDate) = 2025 ignore the index on OrderDate?

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_OrderDate ON dbo.Orders (OrderDate);
GO

-- 6a. BROKEN: the column is wrapped in a function.
-- Predict: seek or scan? ____   Reads: ____
-- In the plan: compare Estimated Number of Rows with Actual Number of Rows.
SELECT COUNT(*) FROM dbo.Orders WHERE YEAR(OrderDate) = 2025;

-- 6b. FIX: the same question as a range on the raw column.
-- Predict: seek or scan? ____   Reads: ____   Estimated vs actual rows: ____
SELECT COUNT(*) FROM dbo.Orders WHERE OrderDate >= '2025-01-01' AND OrderDate < '2026-01-01';

-- 6c. Arithmetic on the column has the same effect. Index on Total for this step.
CREATE INDEX IX_Orders_Total ON dbo.Orders (Total);

-- Predict: seek or scan? ____   Reads: ____
SELECT COUNT(*) FROM dbo.Orders WHERE Total * 2 > 1990;

-- Predict: seek or scan? ____   Reads: ____
SELECT COUNT(*) FROM dbo.Orders WHERE Total > 995;

/*
  What to notice
  - 6a: SQL Server must compute YEAR() for every entry before it can compare, so it reads them all.
    The 2025 rows ARE together in the index; SQL Server just can't know that through the function.
  - 6a: the estimate is a guess, because statistics describe OrderDate, not YEAR(OrderDate).
  - 6b: use >= start AND < next start. It's correct whatever the time part is.
  - Rule: do the work on the value, never on the column.
*/
