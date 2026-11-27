# Kloud Kart — Data Diagnosis (Deliverable 1)

> Adapt to the Evalu8 *data findings* template headings before submitting. All figures come from `integrity_checks.sql` and `costing_queries.sql`, run against a fresh load of the supplied extract.
> Amounts are in the currency stored in the database.

**Scope of the extract:** 159,384 orders (total stored value 487,063,959.81), 40,420 customer rows, six tables.
**Method:** read `schema.sql` for the constraints it lacks → one check per missing constraint (`integrity_checks.sql`, 22 checks) → for every non-zero check, measure what it does to a figure Kloud Kart uses (`costing_queries.sql`) → rank by danger to the business, not by row count.

**Figures the business actually reads** (from the brief), used to judge danger:
1. Stock levels and the ability to sell without overselling, especially during the coming flash sales.
2. The Monday customer-spending report: total spent, order count, trailing-12-month spend, running total, top-100 ranking.
3. The low-stock view rolled up through the category tree.
4. The audit trail of stock movements.

---

## Summary ranking

| Rank | Finding | Integrity type | Count | What it does to the business | Danger |
|---|---|---|---|---|---|
| 1 | Negative stock | Domain | 14 products / 27 units | Proof the overselling race is live; blocks the safety-net constraint the flash sale needs | **High** |
| 2 | Status has 15 spellings for 5 meanings | Domain | 15 spellings / 116,394 rows | A report filtering on one spelling sees ~20% of completed spend | **High** |
| 3 | Stock record ≠ inventory log; corrections not auditable | Consistency | 144 products / 2,553 units | 21 products show the wrong low-stock status depending on the source; trail cannot prove why stock changed | **High** |
| 4 | Order totals ≠ line items; NULL item prices | Consistency / Domain | 2,398 + 147 orders | Item-level figures unreliable (single lines worth 870k+); header totals are the safer spend figure | **Medium** |
| 5 | Duplicate customer rows | Entity | 533 groups / 535 surplus rows | Customer count overstated 1.3%; one real top-100 customer missing | **Medium** |
| 6 | Orders pointing at missing customers | Referential | 210 orders | 388,780.89 of completed spend in the reporting window silently dropped by an inner join | **Medium–Low** |
| 7 | Order lines pointing at missing orders | Referential | 692 lines | 968 units / 826,327.80 counted in product sales with no order or customer | **Low** |
| 8 | Sale movements for deleted products | Referential | 120 log rows | Auditor cannot identify what 120 units were | **Low** |
| 9 | "Clearance" category points at a missing parent | Referential | 1 category | No current effect (0 products); would vanish from the rollup if used | **Low** |
| 10 | `order_date` stored without time zone | Type | — | No current effect (Ghana is GMT, no daylight saving) | **Latent** |

**Why this order, and not the order of the counts:** the largest count (116,394 status rows) is ranked second and the smallest real risk (14 products) is ranked first. Negative stock goes first because the coming flash sales (~400 orders in ten seconds on one product) turn the race it reveals from a few units into dozens in seconds, and an oversell reaches customers as refunds and public reviews that cannot be undone. A wrong Monday report leads to a poor decision that can be corrected the following week.

---

## 1. Negative stock — HIGH

| Part | |
|---|---|
| **What is wrong** | No `CHECK (stock_quantity >= 0)`. 14 products have negative stock, 27 units in total (lowest −4: Unilever Keyboard Lite, Asus Fan, LG Mice XL). |
| **How found** | `SELECT … FROM products WHERE stock_quantity < 0` (check 10; costing section 11). |
| **What it costs** | 27 units were sold that did not exist — each one a refund, an apology and a possible bad review, which is the incident Nana described. 13 of the 14 products agree with the inventory log, so these are real sales recorded correctly, not counting errors: **the race condition has left evidence in production.** At flash-sale volumes the same race multiplies. The rows also **block** adding the CHECK constraint that would make overselling impossible to store. |
| **What I would do** | Agree each product's real count (physical check), set the stock to it with a `correction` movement in the inventory log, then add the CHECK constraint, alongside the locking order-placement routine (Deliverable 2). **Risk of the fix:** setting stock to 0 can hide that customers are still owed goods — list the affected orders before correcting. |

## 2. Status has 15 spellings for 5 meanings — HIGH

| Part | |
|---|---|
| **What is wrong** | `orders.status` is free text with no CHECK or lookup table. 15 spellings ( `" completed"` with a leading space, `COMPLETED`, `complete`, `Completed`, `completed`, `Pending`, `pending`, `shipped`, `Shipped`, `Refunded`, `refunded`, `cancelled`, `canceled`, `Cancelled`, `CANCELLED`) for 5 meanings. 116,394 of 159,384 rows are not in a canonical lowercase spelling. |
| **How found** | `GROUP BY status` with the value quoted and its `length()` shown (reveals the hidden space); normalised with `lower(trim(status))` plus `complete→completed`, `canceled→cancelled` (checks 16–17; costing sections 01–03). |
| **What it costs** | Completed orders: 111,351 worth 339,609,366.03. A report filtering `status = 'completed'` sees **22,091 orders worth 66,480,695.79 — about 20% — understating completed spend by 273,128,670.24.** A report excluding only `'cancelled'` keeps **48,601,227.61** of cancelled and refunded orders as spend. Either way, per-customer spend and the top-100 ranking depend on which spelling each customer's orders happened to get. |
| **What I would do** | Normalise once with `UPDATE … SET status = CASE …`, then add `CHECK (status IN ('completed','pending','shipped','refunded','cancelled'))`. **Risk of the fix:** if the application still writes other spellings, the CHECK will reject real orders at checkout — normalise new rows on insert (or confirm the application's spelling) before relying on the CHECK. |

## 3. Stock record ≠ inventory log, and corrections are not auditable — HIGH

| Part | |
|---|---|
| **What is wrong** | Stock is stored twice — `products.stock_quantity` and the running sum of `inventory_log.change_qty` — and nothing keeps them in step. 144 products disagree (122 where the table is lower than the log, 22 higher), 2,553 units of absolute gap; overall the log says 2,255 more units exist (258,593 vs 256,338). Correction notes read "see WhatsApp msg", "??", "adjusted after complaint"; stock-takes are recorded as 0 with no note. |
| **How found** | Join `products` to `sum(change_qty)` per product (check 22; costing sections 12–13). Trail completeness: units in completed + shipped orders (415,712) vs units logged as sales (412,645) (section 16). |
| **What it costs** | **21 products would show the wrong low-stock status** depending on which record is read — directly affecting the low-stock view. Nana's fourth requirement — a trail an auditor can walk — is not met by the existing data: 3,067 fulfilled units (0.7%) have no sale movement, and corrections cannot be traced to a reason. |
| **What I would do** | Treat `products.stock_quantity` as the operational figure (it is what orders decrement), make every stock change from now on write a structured inventory movement inside the same transaction (Deliverable 2), and recommend one physical stock count to reset both records. **Cannot stand behind:** any historical stock figure before that count. |

## 4. Order totals ≠ line items; NULL item prices — MEDIUM

| Part | |
|---|---|
| **What is wrong** | Order value is stored twice: `orders.total_amount` (written at checkout) and `order_items.quantity × unit_price`. 2,398 orders (1.5%) disagree; 148 lines in 147 orders have a NULL `unit_price`, so their item total cannot be computed at all (and `quantity <= 0`-style checks never catch NULL). |
| **How found** | Join orders to the per-order item total (checks 15, 19, 20; costing sections 06–08). |
| **What it costs** | Net difference −3,477,551.62 (headers lower), but the largest gaps are **absurd item values**: order 583621 has a header of 87.35 and one line worth 873,412.65; completed order 551664 has 1,879.21 vs 826,747.16. Item-level figures (product sales, revenue by product) are therefore unreliable. In the trailing 12 months the net difference is only −62,928.42 (179 orders), and the NULL-price orders total 742,179.85 (455,904.42 completed, 12 in the window), so the Monday report is little affected **if it uses header totals.** |
| **What I would do** | Use `orders.total_amount` as the source of truth for spend (decision recorded in Deliverable 3); investigate the five largest gaps by hand; long term, derive the total from validated items. **Risk of the decision:** where the header is wrong and the items are right, spend is misstated for those orders — bounded at 3.48M net across all time. |

## 5. Duplicate customer rows — MEDIUM

| Part | |
|---|---|
| **What is wrong** | No UNIQUE on email. 533 normalised email addresses appear on more than one row: 1,068 rows, 535 surplus out of 40,420. All 533 groups have the same name on every row. |
| **How found** | `GROUP BY lower(trim(email)) HAVING count(*) > 1` (checks 8–9; costing sections 09–10). |
| **What it costs** | Customer count overstated by 535 (1.3%); each affected person's spend is split across rows. Re-ranking by person rather than by row moves **one real customer into the top-100** who is currently missing from it. |
| **What I would do** | Merge each group to one row (re-point orders to the surviving id), then add `UNIQUE (lower(email))`. **Risk of the fix:** low because names match, but check phone numbers before merging — a shared family email would merge two people. |

## 6. Orders pointing at missing customers — MEDIUM–LOW

| Part | |
|---|---|
| **What is wrong** | No foreign key `orders.customer_id → customers`. 210 orders reference 190 customer ids that do not exist (no NULL customer ids — counted separately: 0). |
| **How found** | Anti-join orders → customers (checks 3–4; costing section 04). |
| **What it costs** | Worth 665,180.61 (388,780.89 completed). **All dated Sep 2025 – Aug 2026, i.e. inside the trailing-12-month window.** A report that inner-joins orders to customers drops them silently — about 0.1% of completed spend, unattributable to any customer. |
| **What I would do** | Keep the orders; report them as "unknown customer" with a LEFT JOIN; investigate why the customer rows disappeared. **Risk:** deleting them would understate revenue. |

## 7. Order lines pointing at missing orders — LOW

| Part | |
|---|---|
| **What is wrong** | No foreign key `order_items.order_id → orders`. 692 lines reference 689 orders that do not exist. |
| **How found** | Anti-join order_items → orders (check 2; costing section 05). |
| **What it costs** | 968 units worth 826,327.80 appear in product-level sales but belong to no order or customer. They do not reach the customer report. |
| **What I would do** | Exclude from customer reporting; keep for stock reconciliation; investigate deleted orders; add the foreign key (ON DELETE CASCADE) after clean-up. **Risk:** deleting them erases evidence of goods that may have left the warehouse. |

## 8. Sale movements for deleted products — LOW

| Part | |
|---|---|
| **What is wrong** | No foreign key `inventory_log.product_id → products`. 120 sale movements (111 products, Aug 2025 – Aug 2026) reference products that no longer exist. |
| **How found** | Anti-join inventory_log → products (check 7; costing section 14). |
| **What it costs** | An auditor cannot identify what 120 units were. It also shows products are being hard-deleted while their history remains. |
| **What I would do** | Keep the rows; archive products instead of deleting them; add the foreign key with ON DELETE RESTRICT. |

## 9. "Clearance" category points at a missing parent — LOW

| Part | |
|---|---|
| **What is wrong** | `categories.parent_id` has no foreign key. "Clearance" (id 9003) points at parent 8999, which does not exist. |
| **How found** | Self anti-join on categories, then a recursive walk of what sits beneath it (check 6; costing section 15). |
| **What it costs** | **Nothing today** — 0 subcategories, 0 products. But a rollup that starts from the root categories would never show it, so products placed there later would be invisible in the low-stock view. |
| **What I would do** | Make it a root category (`parent_id = NULL`) — decision recorded in Deliverable 3. No risk. |

## 10. `order_date` stored without time zone — LATENT

`timestamp` (no time zone) records a clock reading rather than an instant. Ghana is on GMT all year with no daylight saving, so there is no effect on any current figure; it becomes a risk if systems in other time zones start writing orders. No change recommended now.

---

## Checked and clean

No order lines for missing products; no products in missing categories; no NULL customer ids; no NULL or non-positive product prices; no NULL stock; no zero/negative/NULL item quantities; no blank emails; no orders without lines.

## Looked wrong, but is correct by design (not reported as faults)

- **Negative `change_qty`** on `sale`, `damage` and `correction` movements — that is how outward stock movements are recorded (the schema comment says so).
- **`unit_price` differing from the product's current `price`** — prices change over time; the line records the price paid.
- **`stock_take` movements of 0** — plausibly a count that confirmed the stock; reported only as an auditability gap (no note), not as an error.

## Assumptions made (Nana unavailable)

1. `complete` = `completed`; `canceled` = `cancelled`; case and spacing are not meaningful.
2. Only completed orders count as spend; pending, shipped, refunded and cancelled do not.
3. `orders.total_amount` is the source of truth for spend, because line items contain implausible values and NULL prices.
4. `products.stock_quantity` is the operational stock figure; the inventory log is the trail going forward.
5. Low stock = fewer than 10 units.
6. "Trailing 12 months" = 12 months back from the latest order in the extract.

## What I could not verify

- Which of the two stock records matches the warehouse — only a physical count can settle it.
- Whether the five largest total/item gaps are data-entry errors in the items or the header — needs payment records.
- Why customer, order and product rows were deleted while their references remained.

## Status after this engagement

Re-running the same checks after `schema_changes.sql` (the `data_health` view, `run_all_results.txt`):

| Finding | Before | After | Action |
|---|---|---|---|
| 1. Negative stock | 14 products | 0 | Reset to 0 with a logged correction; `CHECK (stock_quantity >= 0)` added; `place_order` cannot oversell |
| 2. Status spellings | 15 spellings / 116,394 rows | 5 / 0 | Normalised; CHECK constraint added |
| 3. Stock ≠ log | 144 | 144 | Every new movement now logged by trigger; physical count recommended |
| 4. Totals ≠ items / NULL prices | 2,398 / 148 lines | unchanged | Report uses header totals; needs payment records |
| 5. Duplicate customers | 533 groups | unchanged | Merge recommended (memo) |
| 6–8. Orphans | 210 / 692 / 120 | unchanged | Kept on purpose; reported, not deleted |
| 9. Clearance orphan category | 1 | unchanged | Rollup treats it as top-level so it stays visible |
