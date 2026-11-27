# ADR-003: Record every stock change with a trigger and one sanctioned movement routine

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Nana asked for a trail of every stock movement — sale, restock, correction — that an auditor could walk through. The existing log disagrees with the stock figures for 144 products and contains corrections noted "see WhatsApp msg" and "??" (finding F-03). `race_test.py` Test 4 checks that every successful sale left a movement.

## Decision

I added a trigger on `products` that writes an inventory-log row for every change to stock — labelled `sale` with its order number when it comes from `place_order()`, with the reason and note given to `record_stock_movement()` for restocks, returns, damage, corrections and stock-takes, and `manual_update` with the database user's name for anything else — and fixed the reason vocabulary and required notes for corrections, damage and manual edits on new rows.

## Alternatives considered

### Alternative A: write the log row inside each function (my first version)

- **How it would work:** `place_order()` inserts its own `sale` row; other routines insert theirs.
- **Why it is attractive:** simpler — no trigger, everything visible in one function.
- **Why rejected:** any other path — a manual fix, a future script — leaves no trace, which is exactly how the unexplained corrections arose.

### Alternative B: validate the whole historical log and refuse bad rows

- **How it would work:** add the new rules as fully validated constraints.
- **Why it is attractive:** one consistent standard for all data.
- **Why rejected:** the historical rows would fail and would have to be edited or deleted, destroying the evidence an auditor needs. The constraints are `NOT VALID`: new rows must comply; history is kept as found.

## Consequences

- **What this buys:** every future stock change leaves a row with a reason, including manual edits; stock can never be moved below zero by the sanctioned routines; views `stock_audit_trail` (movements with a running balance) and `stock_reconciliation` (where stock and log disagree).
- **What this costs:** one extra insert per stock change (measured write cost of index and trigger maintenance is negligible); a session setting is used to pass the reason to the trigger.
- **What it costs the client if I am wrong:** if someone disables the trigger, gaps return silently. The historical trail is still unreliable.
- **What would make me revisit this:** a requirement for who/when beyond the database user (application user names), or very high write volumes.

## What this survives

Contention: Test 4 fires 12 buyers at 5 units and checks every sale has a movement: 5 sold, 5 movements recorded. A manual `UPDATE` of stock is recorded as `manual_update`. It does not repair the past: a physical count is needed to reset the 144 products whose stock and history disagree.
