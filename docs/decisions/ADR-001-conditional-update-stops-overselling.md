# ADR-001: Stop overselling with one conditional stock update inside place_order

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Twice last month two orders arrived at the same moment, both read "1 in stock", both decided that was enough, and both sold it. Each transaction was correct on its own; together they were wrong. The data confirms it: 14 products were below zero — 27 units sold that did not exist (finding F-01). Marketing expects flash sales of about 400 orders in ten seconds on one product. The order routine is tested by `race_test.py`, run unmodified, which counts any error reaching the caller as a failure and calls the routine inside a `SELECT` (so it must be a function, not a procedure).

## Decision

I built `place_order()` to decrement stock with a single conditional statement under PostgreSQL's default isolation level (Read Committed) — `UPDATE products SET stock_quantity = stock_quantity - qty WHERE product_id = … AND stock_quantity >= qty` — and to write the order, its line and the stock movement in the same transaction; if no row is updated, the buyer is told "out of stock". A `CHECK (stock_quantity >= 0)` constraint sits underneath as a safety net.

## Alternatives considered

### Alternative A: SELECT … FOR UPDATE, then check, then UPDATE

- **How it would work:** lock the product row explicitly while reading the stock, decide in the function, then write the new value.
- **Why it is attractive:** the textbook pattern; every step is visible and easy to explain.
- **Why rejected:** gives the same guarantee in two statements instead of one and holds the lock slightly longer, which every buyer queued behind it pays for during a flash sale.

### Alternative B: SERIALIZABLE isolation with retry

- **How it would work:** run each order at the strictest isolation level; PostgreSQL aborts one of two conflicting transactions with SQLSTATE 40001 and the caller retries.
- **Why it is attractive:** protects against every concurrency anomaly, not only this one, without reasoning about locks.
- **Why rejected:** conflicts become errors that must be retried somewhere. A function cannot commit and restart itself, and the test fails any error that reaches the caller. Retries also multiply exactly when contention is highest — at a flash sale.

### Alternative C: CHECK (stock_quantity >= 0) on its own

- **How it would work:** let the second sale try to drive stock negative and let the constraint reject it.
- **Why it is attractive:** impossible to bypass; one line.
- **Why rejected:** the customer gets an error, not a clean "out of stock", and the test counts it as a crash. Kept as a safety net beneath the chosen mechanism.

### Alternative D: a trigger alone

- **How it would work:** a trigger checks stock on every sale.
- **Why it is attractive:** runs automatically on every write.
- **Why rejected:** see ADR-002 — it does not make simultaneous buyers take turns.

## Consequences

- **What this buys:** exactly one buyer gets the last unit, every time; refusals are clean messages, not errors; no retry logic to maintain; the order, its line and its stock movement can never be separated.
- **What this costs:** buyers of the *same* product are served one after another for the few milliseconds each order takes; order numbers have gaps where an order was refused.
- **What it costs the client if I am wrong:** overselling returns — refunds, apologies, reviews. The guarantee holds only if every stock decrement goes through `place_order()` or `record_stock_movement()`; a hand-typed `UPDATE` is not protected (it is still recorded — ADR-003).
- **What would make me revisit this:** multi-product orders (locks must then be taken in product-id order to avoid deadlocks), sustained contention far above 400 buyers, or a decision to change the default isolation level.

## What this survives

`race_test.py`, unmodified, on a fresh build: Test 1 25/25 rounds; Test 2 exactly 50 of 400 sold, 350 refused, 0 errors, wall clock 4.88 s; Test 3 refused cleanly, stock untouched; Test 4 every sale left a movement — PASSED. Across three runs Test 2 took 2.0–12.7 s (the slowest a cold start); correctness was identical every time. At flash-sale volume buyers queue on one row, each holding it only for a few small inserts; buyers of different products do not wait for each other. A naive "read stock, then write stock" routine passes a single-user test and oversells on the first busy day. The first version of this routine also failed the race test (a later `PERFORM` statement reset PL/pgSQL's "row found" flag so refusals reported success); it was fixed by capturing the row count immediately after the update — a failure only the concurrent test exposed.
