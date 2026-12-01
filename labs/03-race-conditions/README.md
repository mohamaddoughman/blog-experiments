# 03. Race conditions: the double booking

> **Post:** [Race Conditions: 1,000 Customers, One Seat, 16 Winners](https://mohamaddoughman.dev/blog/race-conditions-double-booking) ·
> **Roadmap:** stage 1, #03 · **Level:** Foundation

## Question

*Why does "check then insert" sell the same seat twice under load?*

A tiny booking API has one seat, **12A**. A thousand customers try to book it at the moment the sale opens.
Exactly one of them should hear "yes". The API books the seat six different ways:

| # | Variant | Code | Correct? |
| --- | --- | --- | --- |
| 1 | `naive` | `if (!Any(seat)) Insert(booking)` | No |
| 2 | `transaction` | Same, inside a `READ COMMITTED` transaction | No |
| 3 | `app-lock` | Same, inside a `SemaphoreSlim` | In one process only |
| 4 | `unique-index` | Same naive code + `UNIQUE` index on `SeatId`, duplicate key → 409 | Yes |
| 5 | `seat-read-modify-write` | Load the seat, `if (BookedBy == null) BookedBy = me`, save | No, and the data looks fine |
| 6 | `seat-conditional-update` | `UPDATE Seats SET BookedBy = @me WHERE Id = 1 AND BookedBy IS NULL` | Yes |

All the code is in [`src/RaceLab/Variants.cs`](src/RaceLab/Variants.cs), one method per variant, with comments.

## Run

You need Docker, the .NET 10 SDK and [k6](https://grafana.com/docs/k6/latest/set-up/install-k6/).

```bash
docker compose up -d                 # from the repo root, once (needs .env, see the root README)

# terminal 1: the API (creates the RaceLab database on first start)
cd labs/03-race-conditions/src/RaceLab
dotnet run                           # http://localhost:5300

# terminal 2: the sale
cd labs/03-race-conditions
k6 run -e VARIANT=naive load/book.js
```

Run it once per variant (`VARIANT=transaction`, `app-lock`, ...). Each run resets the tables to one free
seat, warms the API up, then sends 1,000 bookings within half a second. The end of the output:

```
INFO DATABASE: 4 booking row(s) for seat 12A; seat owner = (none)

variant: naive   customers: 1000 over 500 ms   window: 0 ms   instances: 1

  201 "you got seat 12A"   4
  409 "already taken"      996
  other (errors)           0

  customers told "yes" for ONE seat: 4  ->  3 double booking(s)
```

k6 options (`-e NAME=value`): `REQUESTS` (default 1000), `SPREAD_MS` (500), `WINDOW_MS` (0),
`API` (`http://localhost:5300`, or several URLs separated by commas).

## What to watch

- **`customers told "yes"`**: how many customers got a 201 for a single seat. Anything above 1 is a double
  booking.
- **`DATABASE:`** what the tables say afterwards. In the booking-rows variants (1–4) every double booking is
  an extra row. In `seat-read-modify-write` the seat has **one** owner and the table looks perfect: the other
  winners were overwritten, and they only exist in the 201 responses (and in the confirmation emails you sent them).
- **Why it happens:** the check and the insert are two statements. Every request that runs the check before
  the first insert commits sees "free". A transaction doesn't help: at `READ COMMITTED` the read lock is
  released right after the `SELECT`, and there is no row to lock anyway, since "free" means "no row".
- **Why the fixes work:** variants 4 and 6 don't make the check safe. They hand the rule to the database,
  which checks and writes **in one step**: a unique index refuses the second row; a conditional `UPDATE` locks
  the row while it evaluates `BookedBy IS NULL`, so only one `UPDATE` sees NULL. The losers get a 409.

## Try changing

- **`WINDOW_MS=50`** with `naive`: the gap between check and write becomes 50 ms (a payment call, a slow log
  sink, a GC pause). How many double bookings now? A faster API makes the race rarer, never impossible.
- **`SPREAD_MS=50000`** with `naive`: one customer every 50 ms, so requests never overlap. Exactly 1 "yes", with
  the broken code. That's why this bug passes manual testing and quiet days.
- **`app-lock` on two instances.** Start a second API in a third terminal with
  `dotnet run --urls http://localhost:5301`, then
  `k6 run -e VARIANT=app-lock -e WINDOW_MS=100 -e API=http://localhost:5300,http://localhost:5301 load/book.js`.
  Each process has its own lock, so how many customers can win now? Run it a few times: one run can come out
  "correct" by luck. Then run `unique-index` with the same settings and compare the latency: the lock makes
  every customer queue, even the 999 who will hear "taken".
- **`WINDOW_MS=500`** with `seat-conditional-update`: still 1. Look at the code: where would the pause go?
- **`SPREAD_MS=0`:** all 1,000 in the same millisecond. On Windows most fail with "connection refused": the OS
  queue of new connections (~200 on client editions) overflows before the API sees them. Not a race; a
  reminder that the load generator can break first.
- **`transaction` at `Serializable`:** change `IsolationLevel.ReadCommitted` in `Variants.cs`. The double
  bookings go away, but look at the `other (errors)` line and the API log: what is error 1205?
- **See the SQL:** set `"Microsoft.EntityFrameworkCore"` to `"Information"` in `appsettings.json` and book
  once with curl: `curl -X POST "http://localhost:5300/book?variant=seat-read-modify-write&customer=me"`.
  Look at the `WHERE` of the `UPDATE`.

## Results

Measured on my machine: Intel Core i7-14700HX, 32 GB RAM, Windows 11, SQL Server 2022 in Docker 29.8,
k6 2.3.0, 1,000 customers over 500 ms (December 1, 2026). The broken variants give a different count on every
run: compare variants with each other, not with these exact numbers.

| Variant | Settings | Customers told "yes" | Median / p95 latency |
| --- | --- | --- | --- |
| `naive` | default, 4 runs | **10, 1, 12, 16** | 3 / 7–198 ms |
| `naive` | `WINDOW_MS=50`, 2 runs | **119, 139** | 3 / 128 ms |
| `transaction` | default, 2 runs | **22, 19** | 8 / 66 ms |
| `app-lock` | 1 instance | 1 | 738 / 1,289 ms |
| `app-lock` | 2 instances, `WINDOW_MS=100` | 1, then **2** on the next run | 494 / 983 ms (first run) |
| `unique-index` | 2 instances, `WINDOW_MS=100` | 1 | 17 / 355 ms |
| `seat-read-modify-write` | default | **21** (the seat has one owner) | 3 / 124 ms |
| `seat-conditional-update` | default | 1 | 3 / 8 ms |

What the numbers say:

- **Check-then-act loses, but not on every run**, plain or in a transaction: 1 to 16 customers for one seat
  with the same code. One `naive` run came out correct by luck: a race test that passes once proves nothing.
  A wider gap (`WINDOW_MS=50`) makes it much worse, 119–139, because the count is roughly *gap length ×
  arrival rate*.
- **The read-modify-write version hides it.** 21 customers were told "yes", but the table shows one owner: the
  other 20 were overwritten without a trace.
- **An in-process lock is correct on one instance, and slow:** every customer queues behind one door, so the
  median is 738 ms for a database call that takes a few. With two instances it let **2** customers through: each
  process has its own lock. The first two-instance run gave 1: a race that doesn't happen on one run is not fixed.
- **Letting the database decide is correct and fast**, even with two instances and a 100 ms gap: a unique index
  (median 17 ms; the slowest 5% are the customers who were in the race and got rejected by the index) or a
  conditional `UPDATE` (3 ms median, 8 ms p95, the best of all).

## Learn more

- *Designing Data-Intensive Applications* by Martin Kleppmann, chapter 7 "Transactions", sections
  "Preventing Lost Updates" and "Write Skew and Phantoms": the meeting-room booking example is this lab.
- [Handling Concurrency Conflicts](https://learn.microsoft.com/ef/core/saving/concurrency) (EF Core docs): how
  EF Core detects that a row changed since you read it.
- [Time-of-check to time-of-use](https://en.wikipedia.org/wiki/Time-of-check_to_time-of-use) (Wikipedia): the
  same bug outside databases, in file systems and security.
