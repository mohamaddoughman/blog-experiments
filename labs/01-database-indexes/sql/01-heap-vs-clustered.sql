/*
  Round 1: heap vs clustered index
  Question: how does SQL Server find one row, with and without a clustered index?

  How to run every round:
    1. Turn on the actual execution plan: Ctrl+M (Query > Include Actual Execution Plan).
    2. Run the "Start" block once.
    3. For each step: write your prediction in the comment, then select the step's query and press F5.
    4. Check the Messages tab (logical reads) and the Execution plan tab (operators).
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET STATISTICS IO ON;
EXEC dbo.ResetIndexes;
GO

-- 1a. One order by Id, in the HEAP (no index at all).
-- Predict: seek or scan? ____   Logical reads, roughly: ____
SELECT * FROM dbo.OrdersHeap WHERE Id = 742318;

-- 1b. The same order in the CLUSTERED table (sorted by Id).
-- Predict: seek or scan? ____   Logical reads: ____
SELECT * FROM dbo.Orders WHERE Id = 742318;

-- 1c. Same clustered table, but search by CustomerId instead of Id.
-- Predict: seek or scan? ____   Logical reads: ____
SELECT * FROM dbo.Orders WHERE CustomerId = 42;

-- 1d. Look at the tree: how many levels? Compare with the logical reads of 1b.
EXEC dbo.ShowIndexes N'Orders';
EXEC dbo.ShowIndexes N'OrdersHeap';

/*
  What to notice
  - 1a vs 1b: same data, same query. The heap has nowhere to jump to; the clustered index does.
  - 1b reads = the number of Levels in 1d: one page per level of the tree.
  - 1c: the clustered index only helps when you search by ITS key (Id). Round 2 fixes this.
*/
