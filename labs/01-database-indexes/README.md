# 01. Database indexes and query plans

> **Post:** [SQL Server Indexes: 10,527 Reads vs 3](https://mohamaddoughman.dev/blog/sql-server-indexes-query-plans) ·
> **Roadmap:** stage 1, #01 · **Level:** Foundation

## Question

*Why is this query slow, and what does the execution plan say?*

Eight rounds on a 1,000,000-row `Orders` table in SQL Server. In each round you predict what SQL Server will do,
run the query, then check the plan and the number of pages it read. Most rounds show the slow version first, then
the fix.

| Round | Script | What it shows |
| --- | --- | --- |
| 1 | `01-heap-vs-clustered.sql` | Finding one row with no index vs a clustered index; how deep the tree is |
| 2 | `02-nonclustered-seek.sql` | A second index on another column; why its pointer (the clustered key) is free to read |
| 3 | `03-key-lookup-and-covering.sql` | Key lookups, removing them with `INCLUDE`, and `INCLUDE` vs key column |
| 4 | `04-tipping-point.sql` | Why SQL Server ignores a valid index once too many rows match |
| 5 | `05-column-order.sql` | Which queries can seek on `(CustomerId, OrderDate)`, and which can't |
| 6 | `06-sargable.sql` | Why `YEAR(OrderDate) = 2025` can't seek, and the rewrite that can |
| 7 | `07-seek-that-reads-too-much.sql` | A plan that says "Seek" but reads almost everything |
| 8 | `08-count-vs-counter.sql` | `COUNT(*)` per post vs a counter column |

## Run

You need Docker and a SQL client that shows execution plans:
[SSMS](https://learn.microsoft.com/sql/ssms/download-sql-server-management-studio-ssms) (Windows) or the
[MSSQL extension for VS Code](https://marketplace.visualstudio.com/items?itemName=ms-mssql.mssql).

```bash
docker compose up -d          # from the repo root, once (needs .env, see the root README)
```

1. **Connect** to `localhost,14330`, SQL Server authentication, user `sa`, password `MSSQL_SA_PASSWORD` from
   your `.env`. Tick **Trust server certificate** (the local container uses a self-signed one).
   If the connection fails, use `127.0.0.1,14330` instead: `localhost` can resolve to the IPv6 address `::1`,
   and Docker may publish the port on IPv4 only.
2. **Create the data:** open `sql/00-setup.sql` and run it (F5). About 10–30 seconds. The last result set
   shows the tree of `PK_Orders`.
3. **Each round:** open the script, turn on **Include Actual Execution Plan** (`Ctrl+M`), run the `Start` block,
   then for each step:
   1. write your prediction in the comment,
   2. select the step's query and press F5,
   3. read the **Messages** tab and the **Execution plan** tab.

Every round starts by removing the indexes from the previous ones, so you can run them in any order. If a step
fails because an index already exists, run the `Start` block again.

What you should see in the Messages tab:

```
Table 'Orders'. Scan count 0, logical reads 3, physical reads 0, ...
```

## What to watch

**Logical reads** (Messages tab): 8 KB pages read from memory. This is the number to compare. It stays the same
from run to run, while timings change with whatever is cached.

**The plan** (Execution plan tab): read it right to left, that's the direction data flows. Hover over an
operator to see its properties:

| Property | What it tells you |
| --- | --- |
| Operator name | **Seek** (jump into the index), **Scan** (read all of it), **Key Lookup** (go back to the table for missing columns) |
| Seek Predicates | The part of the `WHERE` used to jump through the tree |
| Predicate | The part checked row by row after the jump |
| Number of Rows Read vs Actual Number of Rows | How much it read vs how much it kept |
| Estimated vs Actual Number of Rows | How good SQL Server's guess was. The plan was chosen from the estimate. |
| Number of Executions (on a Key Lookup) | One lookup per row: this is what makes lookups expensive |

`CONVERT_IMPLICIT(int, [@1], 0)` in a seek is harmless: SQL Server turned your literal into a parameter and
converts the *value*. It only hurts when it wraps the *column* (see "Try changing", round 6).

`EXEC dbo.ShowIndexes N'Orders';` shows each index's tree: number of levels, leaf pages, rows, and how full the
leaf pages are.

## Try changing

- **Round 1:** look up an `Id` near the start (`Id = 5`) and near the end (`Id = 999999`) of the table. Do the
  reads change? Why not?
- **Round 3:** make it `SELECT CustomerId, Total, OrderDate` with the covering index from 3b. The Key Lookup
  comes back. Why?
- **Round 4:** find the exact tipping point. Pick a customer from the "everyone else" group, then try
  `CustomerId IN (1, 42)` and other mixes. Compare where the plan flips with the leaf pages of `PK_Orders`.
- **Round 4:** run 4e, then `UPDATE STATISTICS dbo.Orders WITH FULLSCAN;` and run it again. Does the estimate
  change?
- **Round 6:** a string of the wrong type. Create `CREATE INDEX IX_Orders_Status ON dbo.Orders (Status);`, then
  compare `SELECT COUNT(*) FROM dbo.Orders WHERE Status = 'Pending';` with `... WHERE Status = N'Pending';`
  (an `nvarchar` value against a `varchar` column). Where does `CONVERT_IMPLICIT` end up, and what happens to
  the seek? C# strings are sent as `nvarchar` by default.
- **Round 8:** insert 10,000 more likes for `popular-post` one at a time in a loop, then run
  `EXEC dbo.ShowIndexes N'Likes';` again. What happened to the number of leaf pages and how full they are?
  (Random GUIDs land in the middle of the index: page splits.)

## Results

Your numbers may differ by a few pages. Compare the variants with each other, not these absolute numbers
with yours.

| Round | Step | Plan (main operators) | Logical reads |
| --- | --- | --- | --- |
| 1 | 1a heap, one Id | Table Scan | 10,527 |
| 1 | 1b clustered, one Id | Clustered Index Seek | 3 |
| 1 | 1c clustered, by CustomerId | Clustered Index Scan (1,000,000 rows read, 10 returned) | 10,546 |
| 2 | 2a nonclustered seek | Index Seek on `IX_Orders_CustomerId` (2b with `Id`: same, no lookup) | 3 |
| 2 | 2c count whole table | Index Scan on `IX_Orders_CustomerId` (the narrowest structure) | 1,737 |
| 3 | 3a key lookup | Index Seek + Key Lookup (10 executions) + Nested Loops | 33 |
| 3 | 3b covering | Index Seek only | 3 |
| 3 | 3c `INCLUDE`, filter on Total | Index Seek; `Total` in Predicate (20,000 rows read, 1,990 returned) | 60 |
| 3 | 3d key column, filter on Total | Index Seek; both in Seek Predicates (1,990 read, 1,990 returned) | 9 |
| 4 | 4a–4e customers 42 / 4 / 3 / 2 / 1 | Seek + Key Lookup for 42, 4, 3; Clustered Index Scan for 2 and 1. Customer 3: estimated 12.7 rows, actual 1,000 | 33 / 304 / 3,004 / 10,546 / 10,546 |
| 4 | 4f forced index, customer 1 | Index Seek + 20,000 Key Lookups | 61,297 |
| 4 | 4g covering, customer 1 | Index Seek only | 75 |
| 5 | 5a / 5b / 5c / 5d | Seek / Index Scan (date only) / Seek on both columns / Seek on the new date index | 3 / 2,729 / 5 / 59 |
| 6 | 6a `YEAR()` vs 6b range | Index Scan vs Index Seek (6c `Total * 2`: scan, 2,357 vs `Total >`: seek, 16) | 2,236 vs 323 |
| 7 | 7b vs 7c (rows read / returned) | Both Index Seeks: 850,000 / 10,348 vs 10,348 / 10,348 (7a `Id > 0`: Clustered Index Seek, 10,546 reads) | 3,063 vs 41 |
| 8 | 8a / 8b count vs 8c counter | Clustered Index Seek + Stream Aggregate / same / Clustered Index Seek (8d one visitor: 3 reads) | 4 / 1,171 vs 2 |

## Learn more

- [Use The Index, Luke](https://use-the-index-luke.com/sql/table-of-contents) by Markus Winand: how indexes work,
  for any database. Start with "Anatomy of an Index".
- [How to Think Like the SQL Server Engine](https://www.brentozar.com/archive/2020/05/video-how-to-think-like-the-sql-server-engine-all-demo-edition/)
  by Brent Ozar: the same ideas as demos, about 2 hours.
- [Index architecture and design guide](https://learn.microsoft.com/sql/relational-databases/sql-server-index-design-guide)
  (Microsoft Learn): the reference for SQL Server.
