# ADR-006: Count spend as the order total of completed orders, with the definitions below

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Nana is not available and the brief does not define "spend". The data forces the choice: status is spelled 15 ways (F-02), order totals disagree with their lines for 2,398 orders, and 148 order lines have no price (F-04). Line items include implausible values — one order totalling 87.35 has a single line worth 873,412.65.

## Decision

I report spend as `orders.total_amount` for completed orders only, with statuses normalised to five values, and fixed the remaining definitions as follows:

| Question | Decision |
|---|---|
| Which statuses count | `completed` only (`complete` = `completed`; case and spacing ignored) |
| Header total or line items | Header total |
| Trailing 12 months | The 12 calendar months ending with the latest month of normal trading volume (≥ 10% of the median month's completed orders) — so the 24 stray-dated orders (F-11) cannot move it; in live use this is simply the current month |
| Top-100 ties | `RANK()` — anyone tied at 100th is included |
| Running-total order | Order time, then order number, row by row |
| Orders whose customer is missing | Kept as "(unknown customer)" |
| New orders from `place_order()` | Start as `pending` |
| Negative stock found | Reset to 0 with a logged correction, pending a count |

## Alternatives considered

### Alternative A: sum the order lines instead of the order total

- **How it would work:** spend = quantity × unit price per line.
- **Why it is attractive:** itemised and checkable line by line.
- **Why rejected:** some lines are wildly implausible and 147 orders cannot be computed at all because of missing prices.

### Alternative B: count shipped orders as spend too

- **How it would work:** include `shipped` (12,848 orders) with `completed`.
- **Why it is attractive:** those customers have paid and the goods are moving.
- **Why rejected:** the business distinguishes the two statuses; completed is the conservative reading. One line to change if Nana disagrees.

### Alternative C: drop orders whose customer is missing

- **How it would work:** an inner join to customers.
- **Why it is attractive:** every row has a name.
- **Why rejected:** silently removes 388,780.89 of completed spend from the reporting window.

### Alternative D: anchor the 12-month window on the latest order date

- **How it would work:** the window ends in the month of the most recent order.
- **Why it is attractive:** simplest rule; correct when dates are clean.
- **Why rejected:** testing moved the window to August 2027 and then to October 2026 because stray-dated orders are not representative of normal trading and can shift the window away from the latest month with meaningful activity.

## Consequences

- **What this buys:** one consistent definition behind every figure in the report.
- **What this costs:** shipped orders do not appear in spend until completed.
- **What it costs the client if I am wrong:** where a header is wrong and its lines right, that order is misstated — 2,365 orders in the report's window, net 3.27M (3.48M across all time). Payment records would settle it.
- **What would make me revisit this:** Nana's own definition of spend, or payment records that show which total is right.

## What this survives

Live data: once orders flow again, anchor "trailing 12 months" on the current month instead of the latest order. Status values are now enforced, so a new spelling is rejected rather than silently missed by the report.
