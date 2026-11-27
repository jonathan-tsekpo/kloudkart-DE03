# Kloud Kart — Inventory & Order Management

**AmaliTech Data Engineering Track · DE03 SQL for Data Professionals · Jonathan**

Kloud Kart (Accra, ~4,000 orders/day) was overselling its stock and waiting 40 minutes for its Monday report. This repository diagnoses the database, stops overselling, makes the report fast, rolls low stock up the category tree, and records every stock movement — all on the existing PostgreSQL server.

## Deliverables

| # | Deliverable | Where |
|---|---|---|
| 1 | Data diagnosis | [`docs/data_findings.md`](docs/data_findings.md) |
| 2 | Working SQL solution | [`run_all.sql`](run_all.sql) + [`sql/`](sql/) |
| 3 | Key decisions | [`docs/decisions/`](docs/decisions/) — six ADRs (below) |
| — | Measurement report | [`docs/measurement_report.md`](docs/measurement_report.md) |
| — | Raw evidence | [`evidence/`](evidence/) |
| 4 | Memo to Nana | [`docs/client_memo.md`](docs/client_memo.md) |
| 5 | Improvement beyond the brief | [`docs/improvement.md`](docs/improvement.md) + [`sql/08_improvement.sql`](sql/08_improvement.sql) |

### Decision records

| ADR | Decision |
|---|---|
| [ADR-001](docs/decisions/ADR-001-conditional-update-stops-overselling.md) | Stop overselling with one conditional stock update inside `place_order` |
| [ADR-002](docs/decisions/ADR-002-do-not-rely-on-triggers-to-prevent-overselling.md) | Do not rely on a trigger to prevent overselling |
| [ADR-003](docs/decisions/ADR-003-record-every-stock-change-with-a-trigger.md) | Record every stock change with a trigger and one sanctioned movement routine |
| [ADR-004](docs/decisions/ADR-004-precompute-the-monday-report-weekly.md) | Compute the Monday report in one pass and precompute it weekly |
| [ADR-005](docs/decisions/ADR-005-walk-the-category-tree-recursively.md) | Roll low stock up the category tree with a recursive query, no fixed depth |
| [ADR-006](docs/decisions/ADR-006-report-completed-orders-by-order-total.md) | Count spend as the order total of completed orders |

## Nana's four requirements → where they are met

| Requirement | Implemented in | Verified by |
|---|---|---|
| No overselling | `place_order()` — `sql/05_place_order.sql` | `race_test.py` (unmodified) |
| Fast Monday report | `monday_customer_report`, `monday_report_orders` — `sql/06_reports.sql` | `evidence/performance_results.txt` |
| Low stock through the category tree | `low_stock_rollup`, `low_stock_products` — `sql/06_reports.sql` | `evidence/performance_results.txt` |
| Trail of every stock movement | trigger + `record_stock_movement()` + `stock_audit_trail` — `sql/04_audit_trail.sql` | `race_test.py` Test 4 |

## Repository layout

```
kloudkart-de03/
├── README.md                 ← you are here
├── run_all.sql               ← rebuilds everything from a fresh load
├── schema.sql                ← supplied, unmodified
├── load.sql                  ← supplied, unmodified
├── race_test.py              ← supplied, unmodified
├── data/                     ← supplied CSVs (not committed)
├── sql/
│   ├── 01_integrity_checks.sql   diagnosis: 22 checks, one row each
│   ├── 02_costing_queries.sql    diagnosis: what each fault costs
│   ├── 03_schema_changes.sql     id sequences, stock fix, status fix
│   ├── 04_audit_trail.sql        stock-movement trigger, record_stock_movement()
│   ├── 05_place_order.sql        order placement that cannot oversell
│   ├── 06_reports.sql            Monday report, running totals, low-stock rollup
│   ├── 07_indexes.sql            four measured indexes
│   ├── 08_improvement.sql        data_health + reorder_priority
│   └── measure_performance.sql   before/after measurements
├── docs/
│   ├── data_findings.md          Deliverable 1
│   ├── decisions/                Deliverable 3 — ADR-001 … ADR-006
│   ├── measurement_report.md
│   ├── client_memo.md            Deliverable 4
│   └── improvement.md            Deliverable 5
└── evidence/                 ← raw outputs of every script
```

## How to run it

Requirements: Docker, Python 3 with `psycopg2-binary`, the supplied CSVs in `data/`.

```powershell
docker run -d --name kloudkart -e POSTGRES_PASSWORD=kloudkart -p 5432:5432 -v "${PWD}:/lab" postgres:18 -c max_connections=500
docker exec -w /lab -i kloudkart psql -U postgres -f run_all.sql > evidence/run_all_results.txt
$env:DATABASE_URL="postgresql://postgres:kloudkart@localhost:5432/postgres"
python race_test.py > evidence/race_test_results.txt
docker exec -w /lab -i kloudkart psql -U postgres -f sql/measure_performance.sql > evidence/performance_results.txt
```

`max_connections=500` is required: the race test opens 400 connections at once.

## Everyday use

```sql
-- Adwoa, Monday morning
REFRESH MATERIALIZED VIEW CONCURRENTLY monday_customer_report;   -- ~3 s, readers never blocked
SELECT * FROM data_health WHERE issue_count > 0;                  -- check before trusting the numbers
SELECT * FROM monday_customer_report WHERE in_top_100 ORDER BY spend_rank;

-- Operations
SELECT * FROM low_stock_rollup WHERE low_stock_beneath > 0 ORDER BY path;
SELECT * FROM reorder_priority WHERE days_of_stock_left <= 14;
SELECT * FROM record_stock_movement(5391, 20, 'restock', 'supplier delivery 27 Nov');
SELECT * FROM stock_audit_trail WHERE product_id = 5391 ORDER BY created_at;
```

## Results at a glance

| | Result |
|---|---|
| Overselling | PASSED — 25/25 rounds; 400 buyers for 50 units → exactly 50 sold, 0 errors, 4.88 s |
| Monday report | 0.97 s live → 0.62 s with index → **5.2 ms** precomputed |
| Running totals, one customer | 43 ms → **0.44 ms** |
| Low-stock rollup | ~0.02 s, any tree depth |
| Negative-stock products | 14 → **0** |
| Non-standard order statuses | 116,394 → **0** |

## Use of AI

[FILL: one line in your own words.]
