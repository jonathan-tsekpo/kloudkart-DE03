# Key Decisions (Deliverable 3)

> Adapt to the Evalu8 *architecture decision record* template headings. Each decision: context → decision → rejected alternatives → cost to Nana if wrong → what it survives.
> All timings are from `performance_results.txt` on [FILL: your laptop model], Docker Desktop, PostgreSQL 18, full extract (159,384 orders), second (warm) run.

---

## ADR-1 — How overselling is stopped

**Context.** Two orders arriving together each read "1 in stock", each decided it was enough, and each sold it. Nobody wrote a bug: each transaction was right on its own; together they were wrong. The data shows the result: 14 products below zero, 27 units sold that did not exist (diagnosis #1). Marketing expects ~400 orders in ten seconds on one product.

**Decision.** `place_order` uses PostgreSQL's default isolation (Read Committed) and **one conditional, atomic statement**:

```sql
UPDATE products SET stock_quantity = stock_quantity - p_quantity
 WHERE product_id = p_product_id AND stock_quantity >= p_quantity;
```

The statement locks the product row, so a second buyer waits. When the first commits, PostgreSQL re-checks the condition against the *new* stock; if it no longer holds, zero rows change and the buyer is told "out of stock". The order, its line and the stock movement are written in the same transaction, so they commit together or not at all. A `CHECK (stock_quantity >= 0)` constraint is the safety net underneath.

**Verified.** `race_test.py`, unmodified: [FILL: paste your result lines — Test 1 25/25 rounds; Test 2 exactly 50 of 400 sold, wall clock __ s; Test 3 refused cleanly; Test 4 trail intact; PASSED — run N times].

**Rejected alternatives (each had a real advantage):**

| Alternative | Its advantage | Why rejected |
|---|---|---|
| `SELECT … FOR UPDATE`, then check, then `UPDATE` | The textbook pattern; very explicit | Same guarantee in two statements; holds the lock slightly longer for every buyer in the queue |
| `SERIALIZABLE` isolation with retry | Protects against every anomaly, not only this one | Conflicts become errors (SQLSTATE 40001) that must be retried. A function cannot commit and retry itself, and the test fails any error that reaches the caller. Retries also grow with contention — worst exactly at a flash sale |
| `CHECK (stock_quantity >= 0)` alone | Impossible to bypass | Refuses the second sale with an **error**, not a clean "out of stock"; customers would see a failure. Kept as a safety net |
| A trigger alone | Runs on every write automatically | See ADR-2 |

**Cost to Nana if this is wrong.** Overselling returns: refunds, apologies, reviews. The guarantee depends on one condition — every stock decrement goes through `place_order` or `record_stock_movement` (both decrement conditionally). A hand-typed `UPDATE products SET stock_quantity = …` bypasses it (the audit trigger will at least record who did it).

**What it survives.** At flash-sale volume buyers queue on one row; each holds the lock only for a few small inserts, so 400 buyers were served in [FILL: wall clock] s with exactly 50 sales. Orders for *different* products do not wait for each other. Not tested: multi-product orders (would need locks taken in product-id order to avoid deadlocks) and loads beyond 400 simultaneous connections.

**A naive build would have cost** a "read stock, then write stock" function that passes a single-user test and oversells on the first busy day — the bug Kloud Kart already has.

**Testing note.** The first version passed review but failed the race test: in PL/pgSQL, a later `PERFORM` statement silently reset the "row found" flag, so out-of-stock calls reported success. Fixed by recording the row count immediately after the UPDATE. Only running the concurrent test exposed it.

---

## ADR-2 — Would triggers alone have fixed overselling?

**No — but they are the right tool for something else here.** A trigger runs inside each buyer's own transaction and sees the database as that buyer sees it. Two buyers arriving at the same instant each fire their own trigger, and neither can see the other's unfinished sale, so both triggers would still believe the last unit is available. A trigger does not make buyers take turns; a lock does.

What a trigger **is** good for is a reaction that must never be forgotten. That is how the audit trail is built (ADR-3).

---

## ADR-3 — The audit trail

**Decision.** A trigger on `products` writes an `inventory_log` row for **every** change to stock — from `place_order` (reason `sale`, note `order N`), from `record_stock_movement()` (restock, return, correction, damage, stock_take — never below zero, note required for corrections and damage), and from any manual edit (reason `manual_update`, with the database user's name). New constraints fix the reason vocabulary and require notes going forward (`NOT VALID`, so the historical log is preserved exactly as found).

**Rejected:** writing the log row inside each function (first version). Advantage: simpler, no trigger. Rejected because any other path — a manual fix, a future script — would leave no trace, which is how notes like "see WhatsApp msg" and "??" arose.

**Cost if wrong.** The trigger adds one insert to every stock change (measured write cost is negligible — see ADR-4). If someone disables the trigger, the trail has gaps again.

**Cannot stand behind:** the *historical* trail. 144 products disagree with their log (diagnosis #3); a physical count is needed to reset both.

---

## ADR-4 — Making the Monday report fast

**Context.** Adwoa's report takes ~40 minutes. Someone priced a bigger server.

**Decision — three parts:**
1. **One pass.** The report is a single query: totals, order counts, all twelve monthly columns and the ranking are computed in one read of the orders table (conditional aggregates and window functions), instead of one query per figure.
2. **A covering index** on completed orders by customer and date (`orders_completed_customer_date_idx`).
3. **A precomputed copy** (`monday_customer_report`, a materialized view) refreshed once a week; Adwoa reads the copy.

**Measured (full extract, warm cache):**

| | Before indexes | After indexes | Precomputed |
|---|---|---|---|
| Whole Monday report, computed live | 2,530 ms | 1,734 ms | — |
| Whole Monday report, read | — | — | **21.5 ms** |
| Top 100 | — | — | **21.0 ms** |
| One customer's running totals | 202 ms | **0.25 ms** | — |
| One product's audit trail | 102 ms | **1.9 ms** | — |
| Low-stock rollup | 70 ms | 120 ms (no gain — indexes removed) | — |
| Write cost: 1,000 order inserts | 24.4 ms | 25.4 ms (+4%) | — |
| Weekly refresh | — | — | 5.7 s (concurrent) / 1.6 s (plain) |

**Rejected alternatives:**

| Alternative | Its advantage | Why rejected |
|---|---|---|
| Bigger server | No code change | The report runs in under 2 seconds live on an ordinary laptop once written as one pass; the 40 minutes is the query, not the hardware. A bigger server is a monthly bill that leaves a slow query slow |
| Live view only (no precomputed copy) | Always current | 1.7 s is acceptable today, but grows with every order; the precomputed read stays ~20 ms |
| Many more indexes | Faster individual lookups | Two measured indexes (category tree) gave no gain on tiny tables and were removed; every index costs every write |
| Plain refresh instead of concurrent | 3–4× faster refresh (1.6 s vs 5.7 s) | Blocks anyone reading the report while it runs; concurrent costs more time but never blocks |

**Cost to Nana if wrong.** The precomputed report is as old as its last refresh. Refreshed Monday 06:00, it does not include orders placed after that until the next refresh. Fine for a weekly spending review; not for anything sold against live stock (the low-stock views are live, not precomputed).

**Could not verify:** Adwoa's original query was not provided, so the 40-minute figure could not be reproduced; the comparison is between my report computed live and precomputed.

---

## ADR-5 — The category rollup

**Decision.** A recursive query walks the tree to whatever depth exists — no depth is hard-coded; a guard of 20 levels stops a runaway loop. A category's figure counts **distinct products anywhere beneath it**; root totals equal the plain total, which proves nothing is double-counted. Categories whose parent is missing (one: "Clearance") are treated as top-level so they cannot silently disappear.
**Rejected:** joining the category table to itself four times — works today, silently wrong when marketing adds a fifth level.
**Measured:** 70–120 ms for the whole tree.

---

## ADR-6 — Definitions decided without Nana

| Question | Decision | Cost if wrong |
|---|---|---|
| Which orders count as spend? | `completed` only (not pending, shipped, refunded, cancelled) | If shipped should count, spend is understated for in-transit orders |
| Spend from the order header or its lines? | Header `total_amount` — lines contain implausible values (one 87.35 order has a line worth 873,412.65) and 148 have no price | Where the header is wrong and the line right, that order is misstated (≤3.48M net across all time; −62,928 in the last 12 months) |
| "Trailing 12 months" | The 12 calendar months ending with the latest order in the data | Once live data flows, switch to the current month |
| Top-100 ties | `RANK()` — anyone tied at 100th place is included | List may exceed 100 rows; no ties occurred in this extract |
| Running total order | By order time, then order number; row by row | Two orders at the same second appear in order-number order |
| Orders whose customer is missing | Kept as "(unknown customer)" | — (dropping them would hide 388,780.89 of completed spend) |
| Status spellings | Normalised to 5; `complete`=`completed`, `canceled`=`cancelled`; enforced by CHECK | Application inserts with other spellings will now be rejected |
| Negative stock | Reset to 0 with a logged correction, pending a physical count | Customers may still be owed goods for those 27 units |
| New order status | `pending` | — |
| Low stock | Fewer than 10 units | Threshold is a business choice; one number to change |
