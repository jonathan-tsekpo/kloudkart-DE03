-- =====================================================================
-- measure_performance.sql — before/after evidence for the measurement report
-- Run in the TERMINAL (uses psql \echo / \timing / \ir):
--   docker exec -w /lab -i kloudkart psql -U postgres -f sql/measure_performance.sql > evidence/performance_results.txt
-- Conditions to state in the report: your laptop model, Docker Desktop,
-- PostgreSQL 18, full Kloud Kart extract, warm cache (run it twice and
-- quote the second run).
-- The script removes the project indexes, measures, rebuilds them,
-- measures again, and leaves them in place.
-- =====================================================================
\timing on
\pset pager off

\echo '########## BEFORE: no indexes beyond primary keys ##########'
DROP INDEX IF EXISTS orders_completed_customer_date_idx;
DROP INDEX IF EXISTS order_items_order_id_idx;
DROP INDEX IF EXISTS order_items_product_id_idx;
DROP INDEX IF EXISTS inventory_log_product_created_idx;
DROP INDEX IF EXISTS categories_parent_id_idx;
DROP INDEX IF EXISTS products_category_id_idx;
ANALYZE;

\echo '== B1. Monday report computed live (whole report) =='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM monday_customer_report_live;

\echo '== B2. One customer''s running totals =='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM monday_report_orders
 WHERE customer_id = (SELECT min(customer_id) FROM orders WHERE status = 'completed');

\echo '== B3. Low-stock rollup through the category tree =='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM low_stock_rollup;

\echo '== B4. One product''s audit trail =='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM stock_audit_trail
 WHERE product_id = (SELECT min(product_id) FROM products);

\echo '== B5. Write cost: insert 1,000 completed orders (rolled back) =='
BEGIN;
INSERT INTO orders (customer_id, order_date, status, total_amount)
SELECT (SELECT min(customer_id) FROM customers), now(), 'completed', 100.00
  FROM generate_series(1, 1000);
ROLLBACK;


\echo '########## AFTER: indexes from indexes.sql ##########'
\ir 07_indexes.sql

\echo '== A1. Monday report computed live (whole report) =='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM monday_customer_report_live;

\echo '== A2. One customer''s running totals =='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM monday_report_orders
 WHERE customer_id = (SELECT min(customer_id) FROM orders WHERE status = 'completed');

\echo '== A3. Low-stock rollup through the category tree =='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM low_stock_rollup;

\echo '== A4. One product''s audit trail =='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM stock_audit_trail
 WHERE product_id = (SELECT min(product_id) FROM products);

\echo '== A5. Write cost: insert 1,000 completed orders (rolled back) =='
BEGIN;
INSERT INTO orders (customer_id, order_date, status, total_amount)
SELECT (SELECT min(customer_id) FROM customers), now(), 'completed', 100.00
  FROM generate_series(1, 1000);
ROLLBACK;


\echo '########## PRECOMPUTED REPORT (what Adwoa actually runs) ##########'
\echo '== P1. Reading the materialized Monday report =='
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM monday_customer_report;

\echo '== P2. Adwoa''s top 100 =='
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM monday_customer_report WHERE in_top_100 ORDER BY spend_rank;

\echo '== P3. Weekly refresh, without blocking readers =='
REFRESH MATERIALIZED VIEW CONCURRENTLY monday_customer_report;

\echo '== P4. Plain refresh (blocks readers while it runs) =='
REFRESH MATERIALIZED VIEW monday_customer_report;
