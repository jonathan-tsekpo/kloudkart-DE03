-- =====================================================================
-- integrity_checks.sql  —  Kloud Kart data diagnosis (Deliverable 1)
-- ---------------------------------------------------------------------
-- One row per check. issue_count = how many rows slipped through
-- because the schema is missing a constraint.
--
-- Run against a FRESH load, and re-run after every change:
--   docker exec -w /lab -i kloudkart psql -U postgres -f sql/01_integrity_checks.sql > evidence/integrity_results.txt
--
-- NOT checked on purpose (correct by design, not faults):
--   * negative inventory_log.change_qty on sale / damage / correction
--     rows = outward stock movements
--   * order_items.unit_price differing from today's products.price
--     = prices change over time
-- =====================================================================

WITH checks (seq, check_group, check_name, issue_count) AS (

    -- ---------- REFERENTIAL INTEGRITY (missing FOREIGN KEYs) ----------
    SELECT 1, 'referential', 'order_items -> products: orphan product_id', count(*)
      FROM order_items oi
      LEFT JOIN products p ON p.product_id = oi.product_id
     WHERE oi.product_id IS NOT NULL AND p.product_id IS NULL
    UNION ALL
    SELECT 2, 'referential', 'order_items -> orders: orphan order_id', count(*)
      FROM order_items oi
      LEFT JOIN orders o ON o.order_id = oi.order_id
     WHERE oi.order_id IS NOT NULL AND o.order_id IS NULL
    UNION ALL
    SELECT 3, 'referential', 'orders -> customers: orphan customer_id', count(*)
      FROM orders o
      LEFT JOIN customers c ON c.customer_id = o.customer_id
     WHERE o.customer_id IS NOT NULL AND c.customer_id IS NULL
    UNION ALL
    SELECT 4, 'referential', 'orders: NULL customer_id (separate from orphans)', count(*)
      FROM orders
     WHERE customer_id IS NULL
    UNION ALL
    SELECT 5, 'referential', 'products -> categories: orphan category_id', count(*)
      FROM products p
      LEFT JOIN categories c ON c.category_id = p.category_id
     WHERE p.category_id IS NOT NULL AND c.category_id IS NULL
    UNION ALL
    SELECT 6, 'referential', 'categories -> categories: orphan parent_id', count(*)
      FROM categories ch
      LEFT JOIN categories pa ON pa.category_id = ch.parent_id
     WHERE ch.parent_id IS NOT NULL AND pa.category_id IS NULL
    UNION ALL
    SELECT 7, 'referential', 'inventory_log -> products: orphan product_id', count(*)
      FROM inventory_log il
      LEFT JOIN products p ON p.product_id = il.product_id
     WHERE il.product_id IS NOT NULL AND p.product_id IS NULL

    -- ---------- ENTITY INTEGRITY (missing UNIQUE) ----------
    UNION ALL
    SELECT 8, 'entity', 'customers: email addresses shared by >1 row (groups)', count(*)
      FROM (SELECT lower(trim(email))
              FROM customers
             WHERE email IS NOT NULL
             GROUP BY lower(trim(email))
            HAVING count(*) > 1) AS g
    UNION ALL
    SELECT 9, 'entity', 'customers: surplus rows in those groups', coalesce(sum(n - 1), 0)
      FROM (SELECT count(*) AS n
              FROM customers
             WHERE email IS NOT NULL
             GROUP BY lower(trim(email))
            HAVING count(*) > 1) AS g

    -- ---------- DOMAIN INTEGRITY (missing CHECK / NOT NULL) ----------
    UNION ALL
    SELECT 10, 'domain', 'products: negative stock_quantity', count(*)
      FROM products WHERE stock_quantity < 0
    UNION ALL
    SELECT 11, 'domain', 'products: NULL stock_quantity', count(*)
      FROM products WHERE stock_quantity IS NULL
    UNION ALL
    SELECT 12, 'domain', 'products: NULL or non-positive price', count(*)
      FROM products WHERE price IS NULL OR price <= 0
    UNION ALL
    SELECT 13, 'domain', 'order_items: quantity <= 0', count(*)
      FROM order_items WHERE quantity <= 0
    UNION ALL
    SELECT 14, 'domain', 'order_items: NULL quantity', count(*)
      FROM order_items WHERE quantity IS NULL
    UNION ALL
    SELECT 15, 'domain', 'order_items: NULL unit_price', count(*)
      FROM order_items WHERE unit_price IS NULL
    UNION ALL
    SELECT 16, 'domain', 'orders: status spellings in use (5 meanings expected)', count(DISTINCT status)
      FROM orders
    UNION ALL
    SELECT 17, 'domain', 'orders: status rows not in a canonical spelling', count(*)
      FROM orders
     WHERE status IS NULL
        OR status NOT IN ('completed','pending','shipped','refunded','cancelled')
    UNION ALL
    SELECT 18, 'domain', 'customers: NULL or blank email', count(*)
      FROM customers WHERE email IS NULL OR trim(email) = ''

    -- ---------- CONSISTENCY (same fact stored twice) ----------
    UNION ALL
    SELECT 19, 'consistency', 'orders: total_amount <> sum of its items', count(*)
      FROM orders o
      JOIN (SELECT order_id, sum(quantity * unit_price) AS items_total
              FROM order_items GROUP BY order_id) t ON t.order_id = o.order_id
     WHERE t.items_total IS NOT NULL
       AND o.total_amount <> t.items_total
    UNION ALL
    SELECT 20, 'consistency', 'orders: items total cannot be computed (NULL qty/price)', count(*)
      FROM orders o
     WHERE EXISTS (SELECT 1 FROM order_items oi
                    WHERE oi.order_id = o.order_id
                      AND (oi.quantity IS NULL OR oi.unit_price IS NULL))
    UNION ALL
    SELECT 21, 'consistency', 'orders: no order_items at all', count(*)
      FROM orders o
     WHERE NOT EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = o.order_id)
    UNION ALL
    SELECT 22, 'consistency', 'products: stock_quantity <> inventory_log balance', count(*)
      FROM products p
      JOIN (SELECT product_id, sum(change_qty) AS log_balance
              FROM inventory_log GROUP BY product_id) l ON l.product_id = p.product_id
     WHERE p.stock_quantity <> l.log_balance
)
SELECT check_group, check_name, issue_count
  FROM checks
 ORDER BY seq;
