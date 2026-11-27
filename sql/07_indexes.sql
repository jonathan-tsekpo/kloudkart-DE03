-- =====================================================================
-- indexes.sql — chosen from the query plans in measure_performance.sql
-- Each index speeds up named reads and costs a little on every write to
-- its table. Kept deliberately few. In production, build them with
-- CREATE INDEX CONCURRENTLY so the shop keeps taking orders.
-- =====================================================================

-- Report + running totals: completed orders per customer in date order.
-- Partial (completed only) = smaller and cheaper to maintain; INCLUDE lets
-- the running-total query read only the index.
CREATE INDEX IF NOT EXISTS orders_completed_customer_date_idx
    ON orders (customer_id, order_date, order_id)
    INCLUDE (total_amount)
    WHERE status = 'completed';

-- Joining order lines to orders, and finding a product's orders
CREATE INDEX IF NOT EXISTS order_items_order_id_idx   ON order_items (order_id);
CREATE INDEX IF NOT EXISTS order_items_product_id_idx ON order_items (product_id);

-- Audit trail and stock reconciliation: a product's movements in order
CREATE INDEX IF NOT EXISTS inventory_log_product_created_idx
    ON inventory_log (product_id, created_at, log_id);

-- NOT indexed on purpose: categories.parent_id and products.category_id.
-- Measured (measure_performance.sql B3/A3): the rollup took 70 ms without
-- and 120 ms with them — the tables are tiny (94 categories, 4,023
-- products), so a full read is the planner's right choice. An index that
-- buys nothing still costs every write, so they were removed.

ANALYZE;
