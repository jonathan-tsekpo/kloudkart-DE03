-- =====================================================================
-- reports.sql — Nana's requirements 2 and 3
--   * monday_report_orders          : every completed order + running total
--   * monday_customer_report_live   : the Monday report, computed live
--   * monday_customer_report        : the same, precomputed (materialized)
--   * low_stock_rollup              : low stock rolled up the category tree
--   * low_stock_products            : the products behind those numbers
-- Run AFTER schema_changes.sql (relies on normalised status values).
--
-- Decisions (Nana unavailable):
--   * spend = orders.total_amount of COMPLETED orders only
--     (line items contain implausible values and NULL prices — diagnosis #4)
--   * orders whose customer row is missing are kept, as '(unknown customer)'
--   * "trailing 12 months" = the 12 calendar months ending with the latest
--     month of normal trading volume (>= 10% of the median month), so stray
--     orders dated after the extract ends cannot move it (finding F-11);
--     those orders stay in all-time totals
--   * running totals use ROWS framing, ordered by order_date then order_id,
--     so ties on the same timestamp are handled deterministically
--   * top-100 uses RANK(): customers tied at 100th place are all included
--   * low stock = fewer than 10 units; category figures count DISTINCT
--     products anywhere beneath the category; a category whose parent is
--     missing is treated as a root; depth is never hard-coded (guard: 20)
-- =====================================================================

DROP MATERIALIZED VIEW IF EXISTS monday_customer_report;


-- 1. Order level: Adwoa's hand-kept running total, per customer
CREATE OR REPLACE VIEW monday_report_orders AS
SELECT o.order_id,
       o.customer_id,
       coalesce(c.full_name, '(unknown customer)')                AS customer_name,
       o.order_date,
       o.total_amount,
       count(*)          OVER w                                   AS order_number,
       sum(o.total_amount) OVER w                                 AS running_total
  FROM orders o
  LEFT JOIN customers c ON c.customer_id = o.customer_id
 WHERE o.status = 'completed'
WINDOW w AS (PARTITION BY o.customer_id
             ORDER BY o.order_date, o.order_id
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW);


-- 2. Customer level: the Monday report, computed live (one pass over orders)
CREATE OR REPLACE VIEW monday_customer_report_live AS
WITH monthly AS (
    -- completed orders per calendar month, ignoring future dates
    SELECT date_trunc('month', order_date) AS month, count(*) AS completed_orders
      FROM orders
     WHERE status = 'completed'
       AND order_date <= now()
     GROUP BY 1
),
params AS (
    -- Anchor: the latest month with normal trading volume — at least 10% of
    -- a typical (median) month. Stray orders dated after the extract ends
    -- (finding F-11: a handful in Sep-Oct 2026 and 15 in the future) cannot
    -- move the window. In live use every month qualifies, so this is simply
    -- the current month.
    SELECT max(month) AS last_month
      FROM monthly
     WHERE completed_orders >= 0.10 * (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY completed_orders)
                                         FROM monthly)
),
per_customer AS (
    SELECT o.customer_id,
           p.last_month,
           count(*)                                                       AS order_count,
           sum(o.total_amount)                                            AS total_spent,
           sum(o.total_amount) FILTER (WHERE o.order_date >= p.last_month - interval '11 months'
                                         AND o.order_date <  p.last_month + interval '1 month')
                                                                          AS spend_trailing_12m,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '11 months') AS m01,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '10 months') AS m02,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '9 months')  AS m03,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '8 months')  AS m04,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '7 months')  AS m05,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '6 months')  AS m06,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '5 months')  AS m07,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '4 months')  AS m08,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '3 months')  AS m09,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '2 months')  AS m10,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month - interval '1 month')   AS m11,
           sum(o.total_amount) FILTER (WHERE date_trunc('month', o.order_date) = p.last_month)                        AS m12
      FROM orders o
     CROSS JOIN params p
     WHERE o.status = 'completed'
     GROUP BY o.customer_id, p.last_month
)
SELECT pc.customer_id,
       coalesce(c.full_name, '(unknown customer)')           AS customer_name,
       c.email,
       c.city,
       pc.order_count,
       pc.total_spent,
       coalesce(pc.spend_trailing_12m, 0)                    AS spend_trailing_12m,
       to_char(pc.last_month - interval '11 months', 'YYYY-MM') AS window_start_month,
       to_char(pc.last_month, 'YYYY-MM')                      AS window_end_month,
       coalesce(pc.m01, 0) AS m01, coalesce(pc.m02, 0) AS m02, coalesce(pc.m03, 0) AS m03,
       coalesce(pc.m04, 0) AS m04, coalesce(pc.m05, 0) AS m05, coalesce(pc.m06, 0) AS m06,
       coalesce(pc.m07, 0) AS m07, coalesce(pc.m08, 0) AS m08, coalesce(pc.m09, 0) AS m09,
       coalesce(pc.m10, 0) AS m10, coalesce(pc.m11, 0) AS m11, coalesce(pc.m12, 0) AS m12,
       rank() OVER (ORDER BY pc.total_spent DESC)            AS spend_rank,
       rank() OVER (ORDER BY pc.total_spent DESC) <= 100     AS in_top_100
  FROM per_customer pc
  LEFT JOIN customers c ON c.customer_id = pc.customer_id;


-- 3. The precomputed version Adwoa reads on Monday
CREATE MATERIALIZED VIEW monday_customer_report AS
SELECT * FROM monday_customer_report_live;

-- Unique index: needed for REFRESH ... CONCURRENTLY (readers are never blocked)
CREATE UNIQUE INDEX monday_customer_report_customer_uq
    ON monday_customer_report (customer_id);
CREATE INDEX monday_customer_report_rank_idx
    ON monday_customer_report (spend_rank);

-- Weekly refresh (e.g. Monday 06:00, before Adwoa starts):
--   REFRESH MATERIALIZED VIEW CONCURRENTLY monday_customer_report;
-- Adwoa's top 100:
--   SELECT * FROM monday_customer_report WHERE in_top_100 ORDER BY spend_rank;


-- 4. Low stock rolled up the category tree (no hard-coded depth)
CREATE OR REPLACE VIEW low_stock_rollup AS
WITH RECURSIVE tree AS (
    SELECT c.category_id, c.category_name, 1 AS depth, c.category_name::text AS path
      FROM categories c
     WHERE c.parent_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM categories p WHERE p.category_id = c.parent_id)
    UNION ALL
    SELECT c.category_id, c.category_name, t.depth + 1, t.path || ' > ' || c.category_name
      FROM categories c
      JOIN tree t ON c.parent_id = t.category_id
     WHERE t.depth < 20                                         -- termination guard
),
beneath AS (                -- every (ancestor, descendant) pair, including itself
    SELECT category_id AS ancestor_id, category_id AS descendant_id, 0 AS hops
      FROM categories
    UNION ALL
    SELECT b.ancestor_id, c.category_id, b.hops + 1
      FROM beneath b
      JOIN categories c ON c.parent_id = b.descendant_id
     WHERE b.hops < 20                                          -- termination guard
)
SELECT t.category_id,
       t.depth,
       t.path,
       count(DISTINCT p.product_id)                                        AS products_beneath,
       count(DISTINCT p.product_id) FILTER (WHERE p.stock_quantity < 10)   AS low_stock_beneath,
       count(DISTINCT p.product_id) FILTER (WHERE p.stock_quantity = 0)    AS out_of_stock_beneath
  FROM tree t
  JOIN beneath b       ON b.ancestor_id = t.category_id
  LEFT JOIN products p ON p.category_id = b.descendant_id
 GROUP BY t.category_id, t.depth, t.path;

-- Example: SELECT * FROM low_stock_rollup WHERE low_stock_beneath > 0 ORDER BY path;


-- 5. The products behind the rollup, with their full category path
CREATE OR REPLACE VIEW low_stock_products AS
WITH RECURSIVE tree AS (
    SELECT c.category_id, c.category_name::text AS path, 1 AS depth
      FROM categories c
     WHERE c.parent_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM categories p WHERE p.category_id = c.parent_id)
    UNION ALL
    SELECT c.category_id, t.path || ' > ' || c.category_name, t.depth + 1
      FROM categories c
      JOIN tree t ON c.parent_id = t.category_id
     WHERE t.depth < 20
)
SELECT p.product_id,
       p.product_name,
       p.stock_quantity,
       coalesce(t.path, '(no category)') AS category_path
  FROM products p
  LEFT JOIN tree t ON t.category_id = p.category_id
 WHERE p.stock_quantity < 10;
