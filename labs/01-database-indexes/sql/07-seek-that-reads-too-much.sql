/*
  Round 7: a seek that reads too much
  Question: the plan says "Seek". Is the query fast?

  Ctrl+M for the actual plan, run "Start" once, then one step at a time.
  For each seek, hover over it and compare:
    Seek Predicates      the part used to jump through the tree
    Predicate            checked on every row read after the jump
    Number of Rows Read  vs  Actual Number of Rows
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
CREATE INDEX IX_Orders_Status_OrderDate ON dbo.Orders (Status, OrderDate);
GO

-- 7a. A seek on the clustered index... with a range that covers every row.
-- Predict: operator name ____   Reads: ____   (compare with the leaf pages of PK_Orders)
SELECT SUM(Total) FROM dbo.Orders WHERE Id > 0;

-- 7b. BROKEN: Status can seek, but YEAR()/MONTH() hide OrderDate.
-- Predict: rows read ____   rows returned ____   Reads: ____
SELECT Id, Status, OrderDate
FROM dbo.Orders
WHERE Status = 'Shipped' AND YEAR(OrderDate) = 2025 AND MONTH(OrderDate) = 3;

-- 7c. FIX: give the seek both columns.
-- Predict: rows read ____   rows returned ____   Reads: ____
SELECT Id, Status, OrderDate
FROM dbo.Orders
WHERE Status = 'Shipped' AND OrderDate >= '2025-03-01' AND OrderDate < '2025-04-01';

/*
  What to notice
  - Every seek is "jump to a starting point, then read forward until the range ends".
    The jump is always cheap; the cost is how far it reads.
  - 7a: a Clustered Index Seek that reads the whole table. The name tells you how it STARTED, not how much it read.
  - 7b: 'Shipped' is in Seek Predicates, the dates are in Predicate: it reads every shipped order to return one month.
  - 7c: both columns in Seek Predicates. Rows read = rows returned.
*/
