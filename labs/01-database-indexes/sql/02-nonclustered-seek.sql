/*
  Round 2: a nonclustered index
  Question: what does a second, smaller index on CustomerId change?

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_CustomerId ON dbo.Orders (CustomerId);
GO

-- 2a. The query that scanned in round 1 (1c), but only asking for CustomerId.
-- Predict: which index, seek or scan? ____   Logical reads: ____
SELECT CustomerId FROM dbo.Orders WHERE CustomerId = 42;

-- 2b. Add Id to the SELECT. Id is not in the index definition...
-- Predict: does it need a lookup? ____   Logical reads: ____
SELECT Id, CustomerId FROM dbo.Orders WHERE CustomerId = 42;

-- 2c. Count the whole table: every row must be counted.
-- Predict: which index does SQL Server read, and why? ____   Logical reads: ____
SELECT COUNT(*) FROM dbo.Orders;

-- 2d. Compare the two structures: leaf pages of PK_Orders vs IX_Orders_CustomerId.
EXEC dbo.ShowIndexes N'Orders';

/*
  What to notice
  - 2a: the nonclustered index is sorted by CustomerId, so customer 42's entries sit together.
  - 2b: no lookup. Every nonclustered entry carries the clustered key (Id) as its pointer, so Id is free.
  - 2c: a scan is the right choice here, and SQL Server scans the SMALLEST structure that has every row.
*/
