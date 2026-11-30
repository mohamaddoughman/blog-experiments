/*
  Round 5: column order in a composite index
  Question: an index on (CustomerId, OrderDate): which queries can seek on it?

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
  The queries only ask for columns that are in the index, so lookups don't get in the way.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_CustomerId_OrderDate ON dbo.Orders (CustomerId, OrderDate);
GO

-- 5a. Filter on the FIRST column only.
-- Predict: seek or scan? ____   Reads: ____
SELECT Id, CustomerId, OrderDate FROM dbo.Orders WHERE CustomerId = 42;

-- 5b. Filter on the SECOND column only.
-- Predict: seek or scan? ____   Reads: ____
-- In the plan: is OrderDate in "Seek Predicates" or in "Predicate"?
SELECT Id, CustomerId, OrderDate FROM dbo.Orders WHERE OrderDate >= '2026-11-01';

-- 5c. Filter on BOTH: equality on the first, range on the second.
-- Predict: seek or scan? ____   Reads: ____   Which columns appear in Seek Predicates? ____
SELECT Id, CustomerId, OrderDate FROM dbo.Orders WHERE CustomerId = 1 AND OrderDate >= '2026-11-01';

-- 5d. FIX for 5b: an index that STARTS with OrderDate (CustomerId included, so no lookups).
CREATE INDEX IX_Orders_OrderDate ON dbo.Orders (OrderDate) INCLUDE (CustomerId);

-- Predict: seek or scan now? ____   Reads: ____
SELECT Id, CustomerId, OrderDate FROM dbo.Orders WHERE OrderDate >= '2026-11-01';

/*
  What to notice
  - The index is sorted like a phone book: by CustomerId, then by OrderDate WITHIN each customer.
  - 5b: dates are only sorted inside each customer, so across the index they're scattered: nowhere to jump.
  - 5c: equality first, range last. Both columns end up in the Seek Predicates.
  - 5d: one index per access pattern. Index on (A, B) seeks on A, or on A and B; never on B alone.
    Try 5d without INCLUDE (CustomerId): SQL Server ignores the new index. Why? (Hint: round 4.)
*/
