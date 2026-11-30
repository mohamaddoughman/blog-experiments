# 02. Transactions and isolation levels

> **Post:** [SQL Server Isolation Levels: What Actually Goes Wrong](https://mohamaddoughman.dev/blog/sql-server-isolation-levels) ·
> **Roadmap:** stage 1, #02 · **Level:** Intermediate

## Question

*What can actually go wrong at each isolation level?*

Two query windows, side by side, working on the same rows at the same time. In each exercise you run the
steps in order, switching windows, and predict before every step: will it **wait**, return the **old**
value, the **new** one, or **fail**? Most exercises show the problem first, then the fix.

| # | Exercise | What goes wrong | Fix shown |
| --- | --- | --- | --- |
| 1 | `01-blocking` | Nothing: a reader waits for a writer (the default, `READ COMMITTED`) | |
| 2 | `02-dirty-read` | Reading a change that is then rolled back (`READ UNCOMMITTED`, `NOLOCK`) | |
| 3 | `03-non-repeatable-read` | The same row gives two answers in one transaction | `REPEATABLE READ` |
| 4 | `04-phantom` | New rows appear in a count you already made | `SERIALIZABLE` (+ why an index matters) |
| 5 | `05-lost-update` | Two likes at once, one disappears | `Likes = Likes + 1`; `REPEATABLE READ` turns it into a deadlock |
| 6 | `06-write-skew` | Two checks pass, together they break the rule | `UPDLOCK, HOLDLOCK` on the check |
| 7 | `07-deadlock` | Two transfers wait for each other forever | Same lock order |
| 8 | `08-rcsi` | Readers read old versions instead of waiting (RCSI, the Azure SQL default); `SNAPSHOT` update conflict | |

The problems, from mildest to hardest to notice:

| Problem | What happens | Prevented from |
| --- | --- | --- |
| Dirty read | You read a change that is later rolled back | `READ COMMITTED` |
| Non-repeatable read | You read a row twice and it changed in between | `REPEATABLE READ` |
| Phantom | You run the same `WHERE` twice and new rows appear | `SERIALIZABLE` |
| Lost update | Two transactions read, compute, write: one write overwrites the other | No level by itself: write atomically, or lock the read |
| Write skew | Two transactions check the same rule, then change different rows | `SERIALIZABLE` (via a deadlock), or lock the rows you checked |

## Run

You need Docker and a SQL client that can open two query windows:
[SSMS](https://learn.microsoft.com/sql/ssms/download-sql-server-management-studio-ssms) (Windows) or the
[MSSQL extension for VS Code](https://marketplace.visualstudio.com/items?itemName=ms-mssql.mssql).

```bash
docker compose up -d          # from the repo root, once (needs .env, see the root README)
```

1. **Connect** to `localhost,14330`, SQL Server authentication, user `sa`, password `MSSQL_SA_PASSWORD` from
   your `.env`. Tick **Trust server certificate**. If the connection fails, use `127.0.0.1,14330`.
2. **Create the data:** open `sql/00-setup.sql` and run it (F5). It creates the `IsolationLab` database.
3. **Each exercise has two files**, `NN-name-A.sql` and `NN-name-B.sql`. Open both and put the windows side
   by side (in SSMS: right-click a tab → **New Vertical Tab Group**). Then:
   1. run the steps **in number order**, switching windows when the next number is in the other file,
   2. select only that step's lines and press F5,
   3. write your prediction in the comment before you run it.

A step that waits shows **Executing query...** and keeps spinning. That's the point: leave it, and go to
the next step in the other window. Most exercises start with step 1 in window B; exercise 8 starts in A.

## What to watch

**Waiting or not.** The spinner is the result: a lock is blocking you.

**`EXEC dbo.ShowLocks;`** (from either window, while the other one waits) lists every lock in the database:

| Column | What it tells you |
| --- | --- |
| Resource | `KEY` (one row in an index), `PAGE`, `OBJECT` (the table) |
| Mode | `S` shared (read), `X` exclusive (write), `U` update (read now, write later), `IS`/`IX` intent ("something below me is locked"), `RangeS-S` / `RangeI-N` (a range, not just a row: `SERIALIZABLE`) |
| Status | `GRANT` = held, `WAIT` = waiting for it |

The second result set shows who is blocked by whom.

**Red errors** are results too: `1205` is a deadlock victim, `3960` is a `SNAPSHOT` update conflict. In both
cases SQL Server rolled that transaction back, and the application would retry it.

## Try changing

- **Exercise 1:** read the whole table (`SELECT SUM(Balance) ...`) instead of one row. Does a scan wait?
- **Exercise 4:** insert an account that does **not** match the query (Balance 50) at `SERIALIZABLE`. Then
  add `CREATE INDEX IX_Accounts_Balance ON dbo.Accounts (Balance);` and try again. What changed, and why?
- **Exercise 5:** read with `WITH (UPDLOCK)` in part 1. Where does the second visitor wait now?
- **Exercise 5 with RCSI on** (run step 1 of exercise 8 first): is the like still lost?
- **Exercise 6:** run part 1 at `SERIALIZABLE` instead of `SNAPSHOT`.

## Results

What each exercise did on my machine. Behaviour, not timings: it should be the same on yours.

| # | Step | What happened |
| --- | --- | --- |
| 1 | B reads a row A is changing | Bob's row: returns at once. Alice's row: waits (S requested vs A's X), then returns **0** at A's `COMMIT`. `SUM(Balance)` waits too (the scan reaches Alice's row) |
| 2 | B reads at `READ UNCOMMITTED` | No waiting: B reads **0** (A's uncommitted change). A rolls back, B reads 100: B saw a balance that never existed. `WITH (NOLOCK)` does the same |
| 3 | A reads twice at `READ COMMITTED` / `REPEATABLE READ` | `READ COMMITTED`: B's update goes through at once, A reads 100 then **50** in one transaction. `REPEATABLE READ`: A keeps its S lock, B's update **waits** until A commits; A reads 100 both times |
| 4 | A counts twice at `REPEATABLE READ` / `SERIALIZABLE` | `REPEATABLE READ`: Dan's insert goes through, A counts **1 then 2** (a phantom). `SERIALIZABLE`: Dan **waits** (RangeS-S on every key + infinity). No index on `Balance`: Eve (50, doesn't match) **waits too**. With an index on `Balance`: Eve goes through, Dan still waits |
| 5 | Two likes: read-add-write / `Likes + 1` / `REPEATABLE READ` | Read-add-write: **11** instead of 12, no error (lost update). `Likes = Likes + 1`: B waits for A, final **12**. `REPEATABLE READ`: both hold S, both want X: **deadlock**, one window gets error 1205 and is rolled back |
| 6 | Two doctors sign off at `SNAPSHOT` / with `UPDLOCK` | `SNAPSHOT`: both see 2 on call, both sign off (different rows: no wait, no error): **nobody on call**. `UPDLOCK, HOLDLOCK` on the check: Bob's check **waits** for Alice's commit, then sees **1** and stays |
| 7 | Opposite order / same order | Opposite order: A holds row 1 and waits for 2, B holds 2 and waits for 1: **deadlock**, B got error 1205, its whole transfer rolled back (Alice 90, Bob 110). Same order (row 1 first): B **waits at its first update**, holding nothing; no deadlock, both transfers complete |
| 8 | B reads with RCSI; A updates at `SNAPSHOT` | RCSI: B reads **100** at once (last committed version, no waiting), then 0 after A's commit. `SNAPSHOT`: A reads 100 twice although B committed 50; A's update fails with **error 3960** (update conflict) |

## Learn more

- [Transaction locking and row versioning guide](https://learn.microsoft.com/sql/relational-databases/sql-server-transaction-locking-and-row-versioning-guide)
  (Microsoft Learn): the reference for every lock mode and level used here.
- [SET TRANSACTION ISOLATION LEVEL](https://learn.microsoft.com/sql/t-sql/statements/set-transaction-isolation-level-transact-sql)
  (Microsoft Learn): what each level guarantees, in one page.
- *Designing Data-Intensive Applications* by Martin Kleppmann, chapter 7 "Transactions": the clearest
  explanation of lost updates and write skew, for any database.
