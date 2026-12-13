# 04. Redis lock vs DB lock: 1,000 requests, one seat

> **Post:** coming soon ·
> **Roadmap:** stage 1, #04 · **Level:** Foundation

## Question

*Which locking approach books one seat exactly once under 1,000 concurrent requests, and what does each cost
in latency?*

[Lab 03](../03-race-conditions) ended with a rule: if the decision fits in one SQL statement, let the database
do it (`UPDATE ... WHERE BookedBy IS NULL`). But often it doesn't. Here, every booking **reads** the seat,
**charges the card** (a 50 ms call, `WORK_MS`), and only then **writes**. Something has to protect that gap.
Each variant puts the protection in a different place:

| Variant | Where the protection lives | Idea |
| --- | --- | --- |
| `no-lock` | nowhere | The broken baseline: read, work, write |
| `db-updlock` | SQL Server, on the seat row | **Pessimistic:** `SELECT ... WITH (UPDLOCK)` in a transaction. The next customer waits *before* reading |
| `optimistic` | nowhere until the write | **Optimistic:** read freely, write only if the row's `rowversion` is unchanged, otherwise "taken" |
| `redis-lock` | Redis, on the key `lock:seat:1` | **Pessimistic, outside the database:** `SET NX PX`, poll until you get it, release with a Lua script |
| `conditional-update` | no gap at all | Lab 03's fix, as the speed limit. Ignores `WORK_MS`: there's no "between" to put it in |

All the code is in [`src/LockLab/Variants.cs`](src/LockLab/Variants.cs), one commented method per variant.

## Run

You need Docker, the .NET 10 SDK and [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/). This lab uses
**both** containers, SQL Server and Redis.

```bash
docker compose up -d                 # from the repo root, once (needs .env, see the root README)

# terminal 1: the API (creates the LockLab database on first start)
cd labs/04-redis-vs-db-lock/src/LockLab
dotnet run                           # http://localhost:5400

# terminal 2: the sale
cd labs/04-redis-vs-db-lock
k6 run -e VARIANT=db-updlock load/book.js
```

Each run resets the seat (and deletes any leftover Redis lock), warms the API up, then sends 1,000 bookings
within half a second. The end of the output:

```
INFO DATABASE: seat 12A owner = customer-9

variant: db-updlock   customers: 1000 over 500 ms   work: 50 ms   instances: 1

  201 "you got seat 12A"   1
  409 "already taken"      999
  other (errors)           0

  customers told "yes" for ONE seat: 1  ->  correct

  latency: median 1018 ms, p95 1485 ms, max 1540 ms
```

k6 options (`-e NAME=value`): `WORK_MS` (default 50), `LOCK_TTL_MS` (10000), `POLL_MS` (10), `REQUESTS` (1000),
`SPREAD_MS` (500), `API` (`http://localhost:5400`, or several URLs separated by commas).

## What to watch

- **Correct or not:** `customers told "yes"` must be 1. Then run the locks on **two instances**: unlike lab 03's
  `SemaphoreSlim`, these locks live outside the process, so they should hold.
- **Latency, and who pays it.** A pessimistic lock makes everyone **wait in line** before reading, even the 999
  who will hear "taken". The optimistic version makes nobody wait; instead, the customers who were in the race do
  their 50 ms of work for nothing and find out at the end.
- **How the waiting works.** SQL Server keeps a queue of waiters and wakes the next one the moment the lock is
  free. Redis has no "wait for this key" command: each waiter asks, sleeps `POLL_MS`, and asks again. Compare
  the `db-updlock` and `redis-lock` medians.
- **The Redis lock's TTL** is there so a crashed instance doesn't hold the lock forever. But the lock doesn't
  know whether you're still working: when the TTL runs out, the next customer gets it.

## Try changing

- **Two instances.** In a third terminal: `dotnet run --urls http://localhost:5401`. Then add
  `-e API=http://localhost:5400,http://localhost:5401` to any run. Which variants stay at 1?
- **`LOCK_TTL_MS=20`** with `redis-lock` (the lock lives 20 ms, the work takes 50 ms). How many winners now?
  What would you need to make a lock that can expire safe? (That's the next lab in the series.)
- **`POLL_MS=1`** with `redis-lock`: faster? What does it cost Redis? (Each waiter now asks up to 1,000 times a
  second.)
- **`WORK_MS=0`**: the gap is only the SQL round trips. Which variant gains the most?
- **`WORK_MS=500`** with `db-updlock`: 1,000 customers wait behind one 500 ms payment. What happens to p95, and
  to the SQL connection pool (100 connections by default) while they all hold a transaction open?
- **Optimistic, but different data.** For a seat, a version conflict means "taken". What if the row were a
  shopping cart, where a conflict only means "someone changed something"? (Look at the `catch` in
  `OptimisticAsync`: you'd reload and retry instead.)

## Results

Measured on my machine (Intel i7-14700HX, 32 GB RAM, Windows 11, SQL Server and Redis in Docker Desktop,
Dec 13, 2026), one run each. The broken variant gives a different count on every run: compare variants with each
other, not with these exact numbers.

| Variant | Settings | Customers told "yes" | Median / p95 latency |
| --- | --- | --- | --- |
| `no-lock` | default | 41 | 62 / 628 ms |
| `db-updlock` | default | 1 | 1,075 / 1,508 ms |
| `optimistic` | default | 1 | 14 / 165 ms |
| `redis-lock` | default | 1 | 6,404 / 13,298 ms |
| `conditional-update` | default | 1 | 3 / 12 ms |
| `no-lock` | 2 instances | 65 | 259 / 526 ms |
| `db-updlock` | 2 instances | 1 | 846 / 1,387 ms |
| `optimistic` | 2 instances | 1 | 4 / 214 ms |
| `redis-lock` | 2 instances | 1 | 6,361 / 13,263 ms |
| `conditional-update` | 2 instances | 1 | 3 / 13 ms |
| `redis-lock` | `LOCK_TTL_MS=20` | 4 | 6,191 / 13,137 ms |
| `redis-lock` | `POLL_MS=1` | 1 | 3,215 / 7,977 ms |
| `no-lock` | `WORK_MS=0` | 26 | 3 / 109 ms |
| `db-updlock` | `WORK_MS=0` | 1 | 585 / 1,006 ms |
| `optimistic` | `WORK_MS=0` | 1 | 3 / 8 ms |
| `redis-lock` | `WORK_MS=0` | 1 | 5,983 / 12,939 ms |
| `db-updlock` | `WORK_MS=500` | 1 | 984 / 1,427 ms |

## Learn more

- [SET](https://redis.io/docs/latest/commands/set/) (Redis docs): `NX` and `PX`, and the recommended pattern for
  a simple lock (random value, release with a script).
- [How to do distributed locking](https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html)
  by Martin Kleppmann: what goes wrong when a lock expires while its holder is still working, and fencing
  tokens.
- [Handling Concurrency Conflicts](https://learn.microsoft.com/ef/core/saving/concurrency) (EF Core docs):
  optimistic concurrency with `rowversion`, and resolving conflicts.
- [Table hints](https://learn.microsoft.com/sql/t-sql/queries/hints-transact-sql-table) (Microsoft Learn):
  `UPDLOCK`, `HOLDLOCK`, `ROWLOCK`.
