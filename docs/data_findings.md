# Data findings — Kloud Kart Ltd.

## Summary

I reviewed the schema for missing constraints, ran 22 integrity checks (`sql/01_integrity_checks.sql`), and measured how the findings affect Kloud Kart's business figures (`sql/02_costing_queries.sql`). All checks used a fresh load of the supplied extract. Findings are ranked by business risk, not by the number of affected rows.

The two highest-risk findings are **negative stock** and **inconsistent order-status values**. Fourteen products had negative balances, representing 27 units sold despite being unavailable—a sign that overselling has occurred and could worsen during flash sales. Separately, 15 status spellings mean a report filtering for `"completed"` captures only about 20% of completed-order spend, understating it by 273.1 million. Both issues have been addressed in this engagement. Stock balances still disagree with their movement histories for 144 products and require a physical count. This report documents ten findings and explains three apparent issues that are expected behavior.

**Why negative stock ranks above status issues, despite affecting fewer rows:** Status errors can distort a report, but the report can be corrected. Overselling during a flash sale affects customers directly and may lead to cancellations, refunds, and negative reviews. The negative balances also had to be resolved before the database could enforce a safeguard against stock falling below zero.

## Reconciliation

| Stage | Rows | Row-count change | Reason |
|---|---|---|---|
| Orders from extract | 159,384 | — | Source row count |
| Orders after status normalisation | 159,384 | 0 | 116,394 statuses standardised; no rows deleted |
| Completed orders (report scope) | 111,351 | −48,033 | Excluded: pending 16,009; shipped 12,848; cancelled 12,697; refunded 6,479 |
| Customers in Monday report | 38,036 | — | One per customer with completed orders; missing customers grouped as "(unknown customer)" |
| Inventory movements | 282,352 → 282,366 | +14 | Corrections for 14 products reset to zero |

## Findings, ranked by risk

### F-01: Negative stock balances — Severity: High

- **What it is:** the database had no `CHECK (stock_quantity >= 0)` constraint. Fourteen products had negative balances; the lowest was −4 (Unilever Keyboard Lite, Asus Fan, and LG Mice XL).
- **How I detected it:** queried for `stock_quantity < 0` (check 10; costing section 11).
- **Scale:** 14 products, 27 units.
- **Business impact:** 27 units were sold despite not being available, potentially requiring refunds or customer follow-up. For 13 of the 14 products, the negative balance agrees with the inventory log, providing evidence that overselling occurred. The negative balances also prevented the database from enforcing a non-negative-stock constraint.
- **WHat I did about:** reset each affected balance to 0 and recorded a `correction` movement with a reason; added the CHECK constraint; and implemented `place_order()` to prevent overselling (ADR-001).
- **Residual risk:** customers may still be owed goods or refunds for those units. A physical count is needed to confirm current stock.

### F-02: Inconsistent order-status values — Severity: High

- **What it is:** `orders.status` accepts free text, resulting in 15 spellings for five meanings: `" completed"` (leading space), `COMPLETED`, `complete`, `Completed`, `completed`, `Pending`, `pending`, `shipped`, `Shipped`, `Refunded`, `refunded`, `cancelled`, `canceled`, `Cancelled`, and `CANCELLED`.
- **How I detected it:** grouped by the raw status, displayed each value and its length, then compared values after `lower(trim())` (checks 16–17; costing 01–03).
- **Scale:** 15 spellings; 116,394 of 159,384 rows non-standard.
- **Business impact:** 111,351 completed orders are worth 339,609,366.03. A report filtering for `status = 'completed'` returns only 22,091 orders worth 66,480,695.79—about 20% of completed spend—understating it by 273,128,670.24. A report that excludes only `'cancelled'` also incorrectly counts 48,601,227.61 in cancelled and refunded orders as spend. Customer spend and top-100 rankings can likewise vary depending on the spelling used.
- **Action taken:** standardised statuses to five values, added a CHECK constraint, and updated `place_order()` to write a standard value.
- **Residual risk:** other application paths that attempt to write a non-standard status will now be rejected. Those paths must be updated to use the standard values.

### F-03: Stock balances disagree with movement history — Severity: High

- **What it is:** stock is represented both by `products.stock_quantity` and by the running sum of `inventory_log`, with no process ensuring they stay aligned. Some corrections have vague notes such as "see WhatsApp msg" or "??"; some stock-takes are logged as 0 without an explanatory note.
- **How I detected it:** compared each product's stock balance with its summed inventory movements (check 22; costing 12–13, 16).
- **Scale:** 144 products, 2,553 units of absolute gap (log totals 258,593 vs table 256,338); 3,067 units in completed and shipped orders (0.7%) with no sale movement.
- **Business impact:** 21 products could have different low-stock statuses depending on which record is used. The existing movement history also cannot explain all stock changes.
- **Action taken:** added a trigger to record future stock changes with a reason (ADR-003) and created `stock_reconciliation` to identify disagreements.
- **Residual risk:** historical balances remain unverified until a physical count is used to reconcile both records.

### F-04: Order totals disagree with line values — Severity: Medium

- **What it is:** order value is stored in both the order header and its item lines, but no constraint keeps the two totals consistent. `unit_price` can also be NULL.
- **How I detected it:** compared each order's header total with the sum of its line values (checks 15, 19, 20; costing 06–08).
- **Scale:** 2,398 orders (1.5%) have mismatched totals; 148 lines across 147 orders have no unit price.
- **Business impact:** header totals are lower by a net 3,477,551.62. Some individual line values appear implausible; for example, order 583621 has a header total of 87.35 and a line total of 873,412.65. Over the trailing 12 months, the net difference is −62,928.42 across 179 orders. Orders containing unpriced lines total 742,179.85; 455,904.42 relates to completed orders, and 12 of those orders fall within the reporting window. The Monday report is minimally affected because it uses header totals.
- **Action taken:** the report uses order-header totals for spend (ADR-006).
- **Residual risk:** any order with an incorrect header total and correct line values will still be misstated.

### F-05: Duplicate customer rows — Severity: Medium

- **What it is:** the database does not require customer email addresses to be unique.
- **How I detected it:** grouped emails after `lower(trim(email))` and selected groups with more than one row (checks 8–9; costing 09–10).
- **Scale:** 533 email addresses appear across 1,068 rows, leaving 535 surplus rows among 40,420 customers. Each duplicate group has the same name.
- **Business impact:** the customer count is overstated by 1.3%, individual spend can be split across duplicate records, and a real high-spending customer may be absent from a row-based top-100 ranking.
- **Action taken:** documented the issue and recommended merging duplicate records in the memo.
- **Residual risk:** until records are merged, a top-100 ranking may omit a customer's combined spend.

### F-06: Orders reference missing customers — Severity: Medium–Low

- **What it is:** no foreign key ensures that each order's customer exists in `customers`.
- **How I detected it:** used an anti-join to find orders without a matching customer (checks 3–4; costing 04).
- **Scale:** 210 orders reference 190 missing customer IDs; none have a NULL customer ID.
- **Business impact:** these orders total 665,180.61, including 388,780.89 in completed orders. All fall within the September 2025–August 2026 reporting window. An inner join would silently omit them, excluding about 0.1% of completed spend.
- **Action taken:** retained these orders in the report under "(unknown customer)".
- **Residual risk:** the spend cannot be attributed to a specific customer until the missing customer records are resolved.

### F-07: Order lines reference missing orders — Severity: Low

- **What it is:** no foreign key ensures that each `order_items` row refers to an existing order.
- **How I detected it:** used an anti-join to find lines without a matching order (check 2; costing 05).
- **Scale:** 692 lines, 968 units, 826,327.80.
- **Business impact:** these lines inflate product-level sales but are not included in the customer report.
- **Action taken:** documented the issue and excluded the lines from customer reporting.
- **Residual risk:** product sales totals still include goods that cannot be linked to an order.

### F-08: Stock movements reference deleted products — Severity: Low

- **What it is:** no foreign key ensures that each inventory movement refers to an existing product.
- **How I detected it:** used an anti-join to find movements without a matching product (check 7; costing 14).
- **Scale:** 120 sale movements reference 111 products, dated August 2025–August 2026.
- **Business impact:** the affected movements cannot be associated with identifiable products, indicating that products were hard-deleted.
- **Action taken:** retained and reported these movements; the audit view labels them "(deleted product)".
- **Residual risk:** archiving products instead of deleting them would preserve these references.

### F-09: Clearance category references a missing parent — Severity: Low

- **What it is:** no foreign key validates `categories.parent_id`. The Clearance category (ID 9003) references parent ID 8999, which does not exist.
- **How I detected it:** used a self anti-join and then checked for descendants with a recursive query (check 6; costing 15).
- **Scale:** 1 category, 0 subcategories, 0 products.
- **Business impact:** none currently. A rollup starting only from top-level categories would otherwise omit this category.
- **Action taken:** updated the rollup to treat it as a top-level category so it remains visible (ADR-005).
- **Residual risk:** none identified.

### F-10: Order timestamps have no time-zone information — Severity: Latent

- **What it is:** `order_date` uses `timestamp` (a local clock reading) rather than `timestamptz` (a specific point in time).
- **How I detected it:** schema review.
- **Scale:** every order.
- **Business impact:** none under the current setup, as Ghana remains on GMT year-round without daylight saving.
- **Action taken:** documented the limitation; no schema change was made.
- **Residual risk:** if systems in other time zones write orders, reports may assign orders to the wrong day or month.

## Apparent issues that are expected behavior

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| Negative `change_qty` in the inventory log | Quantities are normally positive | It is how outward movements (sale, damage, correction) are recorded — the schema says so |
| Line `unit_price` differs from the product's current price | The "same" price appears twice | Prices change over time; the line records the price actually paid |
| Stock-take movements of 0 | A movement that moves nothing | A count that confirmed the stock; only the missing note is a weakness (F-03) |

Additional checks found no order lines referencing missing products, products in missing categories, NULL customer IDs, NULL or non-positive prices, NULL stock values, zero/negative/NULL quantities, blank emails, orders without lines, or loops in the category tree.

## Could not verify

- Which of the two stock records matches the warehouse — only a physical count can settle it.
- Whether the largest total/line gaps are errors in the lines or the header — needs payment records.
- Why customer, order and product rows were deleted while references to them remained.
