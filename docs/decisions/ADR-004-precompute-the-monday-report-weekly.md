# ADR-004: Compute the Monday report in one pass and precompute it weekly

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Adwoa's customer-spending report takes about 40 minutes and some Mondays does not finish, so Nana decides without it. Someone priced a bigger server. The brief asks for total spent, order count, monthly spend for the trailing 12 months, a running per-customer total and a top-100 ranking, in seconds on an ordinary laptop, without new infrastructure.

## Decision

I wrote the report as one query that computes every figure in a single pass over the orders (conditional sums and window functions), added one covering index on completed orders by customer and date, and saved the result as a precomputed copy (`monday_customer_report`) refreshed weekly without blocking readers; running totals per order are a live view (`monday_report_orders`).

## Alternatives considered

### Alternative A: a bigger server

- **How it would work:** move the database to more powerful hardware.
- **Why it is attractive:** no code changes; quick to approve.
- **Why rejected:** written as one pass, the full report runs in 0.62 s live on an ordinary laptop. The 40 minutes is the query, not the machine; a bigger server is a monthly bill that leaves a slow query slow — and the brief rules out new cost.

### Alternative B: a live view only, no precomputed copy

- **How it would work:** Adwoa queries the one-pass view directly.
- **Why it is attractive:** always current; nothing to refresh.
- **Why rejected:** 0.62 s is acceptable today but grows with every order; the precomputed read is 5.2 ms and stays flat.

### Alternative C: plain refresh instead of concurrent refresh

- **How it would work:** rebuild the copy with an exclusive lock.
- **Why it is attractive:** 3–4× faster (0.90 s vs 2.83 s).
- **Why rejected:** nobody can read the report while it rebuilds. Concurrent refresh costs more time but never blocks the people waiting for it.

### Alternative D: more indexes

- **How it would work:** index every column the reports touch.
- **Why it is attractive:** each lookup individually faster.
- **Why rejected:** measured — the two indexes added for the category rollup gave no gain on tiny tables and were removed; every index adds cost to every order written.

## Consequences

- **What this buys:** report read in 5.2 ms; top-100 in 6.5 ms; one customer's running totals 42.9 ms → 0.44 ms; one product's trail 27.0 ms → 0.50 ms.
- **What this costs:** the report is as old as its last refresh; 2.83 s of database time per weekly refresh; 1,000 order inserts 24.4 ms → 25.4 ms (+4%) for index maintenance.
- **What it costs the client if I am wrong:** figures refreshed Monday 06:00 miss orders placed after that until the next refresh — fine for a weekly spending review, wrong for anything sold against live stock (stock views are live, not precomputed).
- **What would make me revisit this:** a need for same-day figures (refresh more often — seconds each time), or refresh time growing towards minutes.

## What this survives

Measured on the full extract (159,384 orders, 38,036 customers in the report). Order growth makes the weekly refresh slower but not the Monday read. Not compared against Adwoa's original 40-minute query, which was not supplied.
