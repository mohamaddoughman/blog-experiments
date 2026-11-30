/*
  Round 4: the tipping point
  Question: why does SQL Server sometimes ignore a perfectly valid index?

  Same query, same index; only the customer changes. Customers have
  ~10 (42), 100 (4), 1,000 (3), 5,000 (2) and 20,000 (1) orders.

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_CustomerId ON dbo.Orders (CustomerId);
GO

-- For each customer, predict: seek + lookups, or a full scan? Then note the logical reads.
-- Also compare Estimated vs Actual Number of Rows on the first operator (rightmost).

-- 4a. ~10 orders.    Predict: ____   Reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 42;

-- 4b. 100 orders.    Predict: ____   Reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 4;

-- 4c. 1,000 orders.  Predict: ____   Reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 3;

-- 4d. 5,000 orders.  Predict: ____   Reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 2;

-- 4e. 20,000 orders. Predict: ____   Reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 1;

-- 4f. Was SQL Server right? FORCE the index for customer 1 and compare the reads with 4e.
-- (Index hints are for experiments like this one, not for production code.)
-- Predict: more or fewer reads than 4e? ____   Reads: ____
SELECT * FROM dbo.Orders WITH (INDEX (IX_Orders_CustomerId)) WHERE CustomerId = 1;

-- 4g. FIX: cover the columns the query needs, and the tipping point disappears.
CREATE INDEX IX_Orders_CustomerId_Covering ON dbo.Orders (CustomerId) INCLUDE (OrderDate, Total);

-- Predict: seek or scan for customer 1 now? ____   Reads: ____
SELECT Id, CustomerId, OrderDate, Total FROM dbo.Orders WHERE CustomerId = 1;

/*
  What to notice
  - Somewhere between two of these customers the plan flips from seek + lookups to a full scan.
    Find where, and compare it with the table's leaf pages (EXEC dbo.ShowIndexes).
  - 4f: forcing the index costs about 3 reads per row (one trip down the tree each), far more than the scan.
  - SQL Server chose BEFORE running, from statistics (its estimate of how many rows match).
    Look at the estimate for customer 3: statistics keep at most 200 detailed values per column, so for
    many customers SQL Server only knows the average. Compare with customers 1 and 2.
  - 4g: no lookups means no tipping point. But note it needs only the columns you SELECT, not SELECT *.
*/
