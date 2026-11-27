# ADR-005: Roll low stock up the category tree with a recursive query, with no fixed depth

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Categories nest (Electronics → Phones → Phone Accessories → Cases) and marketing keeps adding levels. The brief forbids hard-coding the depth. `categories.parent_id` has no foreign key, so a missing parent or a loop is possible; one category ("Clearance", id 9003) already points at a parent that does not exist (finding F-09).

## Decision

I built `low_stock_rollup` as a recursive query that walks the tree to whatever depth exists, guarded at 20 levels, counting distinct products anywhere beneath each category, and treating a category whose parent is missing as top-level so it cannot disappear.

## Alternatives considered

### Alternative A: join the category table to itself four times

- **How it would work:** one join per level, four levels deep.
- **Why it is attractive:** simple to read; matches today's tree.
- **Why rejected:** silently stops being right the week marketing adds a fifth level.

### Alternative B: start the walk only from categories with no parent

- **How it would work:** the usual recursive anchor, `parent_id IS NULL`.
- **Why it is attractive:** the standard pattern.
- **Why rejected:** "Clearance" points at a missing parent, so it — and anything later placed beneath it — would never appear in the low-stock view.

### Alternative C: sum stock at every ancestor level and add the levels together

- **How it would work:** join products to each ancestor and total.
- **Why it is attractive:** easy to write.
- **Why rejected:** a product four levels deep is counted four times. Each figure counts distinct products, and the root totals equal the plain total — proof of no double counting.

## Consequences

- **What this buys:** low stock at a glance for every category at any depth, in 70–120 ms for the whole tree; a companion view `low_stock_products` lists the products with their full category path.
- **What this costs:** a slightly longer query to maintain than a fixed join.
- **What it costs the client if I am wrong:** a loop in the tree hides its products from the rollup — this happened (F-12: Seasonal Promotions ↔ Promotions hid 3 low-stock products) and was caught by the rollup's own check (top-level total 1,930 vs 1,933); the loop was fixed and `data_health` now reports any category unreachable from the top.
- **What would make me revisit this:** a tree deeper than 20 levels, or categories with more than one parent.

## What this survives

New levels, missing parents, and loops (stopped by the guard). Low stock is defined as fewer than 10 units — one number to change.
