/*
  Round 3: key lookup, then a covering index
  Question: what does it cost when the index is missing one column, and how do you remove that cost?

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_CustomerId ON dbo.Orders (CustomerId);
GO

-- 3a. BROKEN: Total is not in IX_Orders_CustomerId.
-- Predict: which operators? ____   Logical reads: ____
-- In the plan: hover over Key Lookup and read "Number of Executions". Why that number?
SELECT CustomerId, Total FROM dbo.Orders WHERE CustomerId = 42;

-- 3b. FIX: carry Total in the leaf pages with INCLUDE.
DROP INDEX IX_Orders_CustomerId ON dbo.Orders;
CREATE INDEX IX_Orders_CustomerId_Total ON dbo.Orders (CustomerId) INCLUDE (Total);

-- Predict: what happens to the Key Lookup? ____   Logical reads: ____
SELECT CustomerId, Total FROM dbo.Orders WHERE CustomerId = 42;

-- 3c. INCLUDE vs key column. Customer 1 has 20,000 orders; filter on Total too.
-- In the plan, hover over the Index Seek: compare "Seek Predicates" with "Predicate",
-- and "Number of Rows Read" with "Actual Number of Rows".
-- Predict: rows read ____   rows returned ____   logical reads ____
SELECT CustomerId, Total FROM dbo.Orders WHERE CustomerId = 1 AND Total > 900;

-- 3d. Now make Total a KEY column instead, and run the same query.
DROP INDEX IX_Orders_CustomerId_Total ON dbo.Orders;
CREATE INDEX IX_Orders_CustomerId_Total ON dbo.Orders (CustomerId, Total);

-- Predict: rows read ____   rows returned ____   logical reads ____
SELECT CustomerId, Total FROM dbo.Orders WHERE CustomerId = 1 AND Total > 900;

/*
  What to notice
  - 3a: one Key Lookup per row found. Each one is a trip down the clustered index.
  - 3b: no lookup, and the reads drop to about the depth of the tree.
  - 3c: INCLUDE covers the query but can't be used to seek: every order of customer 1 is read, then filtered.
  - 3d: as a key column, Total is sorted within each customer, so the seek jumps straight to Total > 900.
    Rule: columns you filter or sort on go in the key; columns you only return go in INCLUDE.
*/
