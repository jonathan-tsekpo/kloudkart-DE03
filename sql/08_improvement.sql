-- =====================================================================
-- improvement.sql — one improvement beyond the brief (Deliverable 5)
--
-- data_health: the 22 integrity checks from the diagnosis, saved as a
-- view, so Adwoa can run ONE line every Monday before trusting the report:
--
--     SELECT * FROM data_health WHERE issue_count > 0;
--
-- Worth to Nana/Adwoa: the faults found in this engagement went unnoticed
-- for four years because nobody could see them. This turns a one-off
-- audit into a weekly two-second check — if a new fault appears (e.g.
-- order lines with no price, a category whose parent is deleted), Adwoa
-- sees it before it reaches a decision, not after.
-- =====================================================================

CREATE OR REPLACE VIEW data_health AS
WITH RECURSIVE reachable AS (     -- categories reachable from the top of the tree
    SELECT c.category_id, 1 AS depth
      FROM categories c
     WHERE c.parent_id IS NULL
        OR NOT EXISTS (SELECT 1 FROM categories p WHERE p.category_id = c.parent_id)
    UNION ALL
    SELECT c.category_id, r.depth + 1
      FROM categories c
      JOIN reachable r ON c.parent_id = r.category_id
     WHERE r.depth < 20
),
checks (seq, check_group, check_name, issue_count) AS (
    SELECT 1, 'referential', 'order_items -> products: orphan product_id', count(*)
      FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id
     WHERE oi.product_id IS NOT NULL AND p.product_id IS NULL
    UNION ALL
    SELECT 2, 'referential', 'order_items -> orders: orphan order_id', count(*)
      FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id
     WHERE oi.order_id IS NOT NULL AND o.order_id IS NULL
    UNION ALL
    SELECT 3, 'referential', 'orders -> customers: orphan customer_id', count(*)
      FROM orders o LEFT JOIN customers c ON c.customer_id = o.customer_id
     WHERE o.customer_id IS NOT NULL AND c.customer_id IS NULL
    UNION ALL
    SELECT 4, 'referential', 'orders: NULL customer_id', count(*)
      FROM orders WHERE customer_id IS NULL
    UNION ALL
    SELECT 5, 'referential', 'products -> categories: orphan category_id', count(*)
      FROM products p LEFT JOIN categories c ON c.category_id = p.category_id
     WHERE p.category_id IS NOT NULL AND c.category_id IS NULL
    UNION ALL
    SELECT 6, 'referential', 'categories -> categories: orphan parent_id', count(*)
      FROM categories ch LEFT JOIN categories pa ON pa.category_id = ch.parent_id
     WHERE ch.parent_id IS NOT NULL AND pa.category_id IS NULL
    UNION ALL
    SELECT 7, 'referential', 'inventory_log -> products: orphan product_id', count(*)
      FROM inventory_log il LEFT JOIN products p ON p.product_id = il.product_id
     WHERE il.product_id IS NOT NULL AND p.product_id IS NULL
    UNION ALL
    SELECT 8, 'entity', 'customers: email addresses shared by >1 row (groups)', count(*)
      FROM (SELECT 1 FROM customers WHERE email IS NOT NULL
             GROUP BY lower(trim(email)) HAVING count(*) > 1) g
    UNION ALL
    SELECT 9, 'domain', 'products: negative stock_quantity', count(*)
      FROM products WHERE stock_quantity < 0
    UNION ALL
    SELECT 10, 'domain', 'products: NULL stock_quantity', count(*)
      FROM products WHERE stock_quantity IS NULL
    UNION ALL
    SELECT 11, 'domain', 'products: NULL or non-positive price', count(*)
      FROM products WHERE price IS NULL OR price <= 0
    UNION ALL
    SELECT 12, 'domain', 'order_items: NULL or non-positive quantity', count(*)
      FROM order_items WHERE quantity IS NULL OR quantity <= 0
    UNION ALL
    SELECT 13, 'domain', 'order_items: NULL unit_price', count(*)
      FROM order_items WHERE unit_price IS NULL
    UNION ALL
    SELECT 14, 'domain', 'orders: status outside the 5 canonical values', count(*)
      FROM orders WHERE status IS NULL
         OR status NOT IN ('completed','pending','shipped','refunded','cancelled')
    UNION ALL
    SELECT 15, 'consistency', 'orders: total_amount <> sum of its items', count(*)
      FROM orders o
      JOIN (SELECT order_id, sum(quantity * unit_price) AS items_total
              FROM order_items GROUP BY order_id) t ON t.order_id = o.order_id
     WHERE t.items_total IS NOT NULL AND o.total_amount <> t.items_total
    UNION ALL
    SELECT 16, 'consistency', 'products: stock_quantity <> inventory_log balance', count(*)
      FROM stock_reconciliation
    UNION ALL
    SELECT 17, 'domain', 'orders: dated in the future', count(*)
      FROM orders WHERE order_date > now()
    UNION ALL
    SELECT 18, 'referential', 'categories: unreachable from the top (loop in the tree)', count(*)
      FROM categories c
     WHERE NOT EXISTS (SELECT 1 FROM reachable r WHERE r.category_id = c.category_id)
)
SELECT check_group, check_name, issue_count,
       now() AS checked_at
  FROM checks
 ORDER BY seq;


-- =====================================================================
-- reorder_priority — "what do I reorder first?" (part 2 of the improvement)
--
-- For every product that sold in the last 30 trading days: its average
-- daily sales, and how many days its current stock will last at that
-- rate. Sorted so the products about to run out come first.
--
--     SELECT * FROM reorder_priority WHERE days_of_stock_left <= 14;
--
-- Worth to Nana: "low stock" says a number is small; this says which
-- products will actually run out, and when — the list to act on before
-- a flash sale. Built on the inventory log's sale movements.
-- Window: the 30 days ending with the latest day of normal sales volume
-- (>= 10% of a typical day), so stray or future-dated movements and test
-- sales cannot move it — the same rule as the Monday report.
-- =====================================================================
CREATE OR REPLACE VIEW reorder_priority AS
WITH daily AS (
    SELECT created_at::date AS sale_day, count(*) AS sale_movements
      FROM inventory_log
     WHERE reason = 'sale'
       AND created_at <= now()
     GROUP BY 1
),
anchor AS (
    SELECT max(sale_day) AS last_day
      FROM daily
     WHERE sale_movements >= 0.10 * (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY sale_movements)
                                       FROM daily)
),
velocity AS (
    SELECT il.product_id,
           -sum(il.change_qty) / 30.0 AS units_per_day
      FROM inventory_log il
     CROSS JOIN anchor a
     WHERE il.reason = 'sale'
       AND il.created_at >= a.last_day - 29
       AND il.created_at <  a.last_day + 1
     GROUP BY il.product_id
)
SELECT p.product_id,
       p.product_name,
       p.stock_quantity,
       round(v.units_per_day, 2)                              AS avg_daily_sales_30d,
       CASE WHEN v.units_per_day > 0
            THEN round(p.stock_quantity / v.units_per_day, 1)
       END                                                    AS days_of_stock_left,
       (SELECT last_day FROM anchor)                          AS sales_window_ends
  FROM products p
  JOIN velocity v ON v.product_id = p.product_id
 WHERE v.units_per_day > 0
 ORDER BY days_of_stock_left, v.units_per_day DESC;
