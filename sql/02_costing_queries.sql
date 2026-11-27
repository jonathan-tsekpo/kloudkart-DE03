-- =====================================================================
-- costing_queries.sql  —  turns each integrity count into a number
-- Kloud Kart actually uses (part 3 of each four-part record).
-- ---------------------------------------------------------------------
-- Every result starts with a "section" column so you can tell them apart.
--
-- Run:
--   docker exec -w /lab -i kloudkart psql -U postgres -f sql/02_costing_queries.sql > evidence/costing_results.txt
--
-- Assumptions (Nana unavailable — record these as decisions):
--   * 'completed' / 'complete' in any case or spacing = a completed sale
--   * 'canceled' = 'cancelled'
--   * low stock = stock_quantity < 10
--   * "trailing 12 months" = 12 months back from the latest order_date
-- =====================================================================


-- 01 ---------------------------------------------------------------
-- Status: the exact stored values (quotes reveal hidden spaces)
SELECT '01 status: stored values' AS section,
       '"' || status || '"'        AS stored_value,
       length(status)              AS len,
       count(*)                    AS orders
  FROM orders
 GROUP BY status
 ORDER BY orders DESC;


-- 02 ---------------------------------------------------------------
-- Status: normalised meaning, orders and value
SELECT '02 status: normalised' AS section,
       CASE lower(trim(status))
            WHEN 'complete' THEN 'completed'
            WHEN 'canceled' THEN 'cancelled'
            ELSE lower(trim(status))
       END                    AS meaning,
       count(*)               AS orders,
       sum(total_amount)      AS value
  FROM orders
 GROUP BY 2
 ORDER BY orders DESC;


-- 03 ---------------------------------------------------------------
-- Status: what a naive report gets vs the truth
SELECT '03 status: naive vs true' AS section,
       count(*)          FILTER (WHERE status = 'completed')                           AS naive_completed_orders,
       count(*)          FILTER (WHERE lower(trim(status)) IN ('completed','complete')) AS true_completed_orders,
       sum(total_amount) FILTER (WHERE status = 'completed')                           AS naive_completed_value,
       sum(total_amount) FILTER (WHERE lower(trim(status)) IN ('completed','complete')) AS true_completed_value,
       sum(total_amount) FILTER (WHERE status <> 'cancelled'
                                   AND lower(trim(status)) IN ('cancelled','canceled','refunded'))
                                                                                       AS value_wrongly_kept_by_not_cancelled_filter
  FROM orders;


-- 04 ---------------------------------------------------------------
-- Orders whose customer does not exist
SELECT '04 orders: missing customer' AS section,
       count(*)                       AS orders,
       count(DISTINCT o.customer_id)  AS missing_customer_ids,
       sum(o.total_amount)            AS value,
       sum(o.total_amount) FILTER (WHERE lower(trim(o.status)) IN ('completed','complete')) AS completed_value,
       min(o.order_date)              AS earliest,
       max(o.order_date)              AS latest
  FROM orders o
  LEFT JOIN customers c ON c.customer_id = o.customer_id
 WHERE o.customer_id IS NOT NULL
   AND c.customer_id IS NULL;


-- 05 ---------------------------------------------------------------
-- Order items whose order does not exist
SELECT '05 items: missing order' AS section,
       count(*)                     AS items,
       count(DISTINCT oi.order_id)  AS missing_order_ids,
       sum(oi.quantity)             AS units,
       sum(oi.quantity * oi.unit_price) AS value
  FROM order_items oi
  LEFT JOIN orders o ON o.order_id = oi.order_id
 WHERE oi.order_id IS NOT NULL
   AND o.order_id IS NULL;


-- 06 ---------------------------------------------------------------
-- total_amount vs sum of items: direction and size (NULL lines excluded)
WITH t AS (
    SELECT order_id, sum(quantity * unit_price) AS items_total
      FROM order_items
     GROUP BY order_id
)
SELECT '06 totals: mismatch summary' AS section,
       count(*)                                               AS mismatched_orders,
       count(*) FILTER (WHERE o.total_amount > t.items_total) AS header_higher,
       count(*) FILTER (WHERE o.total_amount < t.items_total) AS header_lower,
       sum(o.total_amount - t.items_total)                    AS net_difference,
       sum(abs(o.total_amount - t.items_total))               AS absolute_difference,
       count(*) FILTER (WHERE o.order_date >= (SELECT max(order_date) FROM orders) - interval '12 months')
                                                              AS in_trailing_12_months,
       sum(o.total_amount - t.items_total)
           FILTER (WHERE o.order_date >= (SELECT max(order_date) FROM orders) - interval '12 months')
                                                              AS net_difference_trailing_12_months
  FROM orders o
  JOIN t ON t.order_id = o.order_id
 WHERE t.items_total IS NOT NULL
   AND o.total_amount <> t.items_total;


-- 07 ---------------------------------------------------------------
-- The five largest mismatches (NULLs pushed to the end)
WITH t AS (
    SELECT order_id, sum(quantity * unit_price) AS items_total, count(*) AS lines
      FROM order_items
     GROUP BY order_id
)
SELECT '07 totals: largest mismatches' AS section,
       o.order_id, o.customer_id, o.order_date, o.status,
       o.total_amount, t.items_total, t.lines,
       o.total_amount - t.items_total AS diff
  FROM orders o
  JOIN t ON t.order_id = o.order_id
 WHERE t.items_total IS NOT NULL
   AND o.total_amount <> t.items_total
 ORDER BY abs(o.total_amount - t.items_total) DESC
 LIMIT 5;


-- 08 ---------------------------------------------------------------
-- Order lines with NULL quantity or unit_price, and the orders they sit in
SELECT '08 items: NULL qty/price' AS section,
       (SELECT count(*) FROM order_items WHERE quantity   IS NULL) AS null_quantity_lines,
       (SELECT count(*) FROM order_items WHERE unit_price IS NULL) AS null_unit_price_lines,
       count(*)                                                    AS orders_affected,
       sum(o.total_amount)                                         AS header_value,
       sum(o.total_amount) FILTER (WHERE lower(trim(o.status)) IN ('completed','complete')) AS completed_header_value,
       count(*) FILTER (WHERE o.order_date >= (SELECT max(order_date) FROM orders) - interval '12 months')
                                                                   AS in_trailing_12_months
  FROM orders o
 WHERE EXISTS (SELECT 1 FROM order_items oi
                WHERE oi.order_id = o.order_id
                  AND (oi.quantity IS NULL OR oi.unit_price IS NULL));


-- 09 ---------------------------------------------------------------
-- Duplicate emails: groups, rows, surplus, same-name share
WITH g AS (
    SELECT lower(trim(email))                       AS e,
           count(*)                                 AS n,
           count(DISTINCT lower(trim(full_name)))   AS names
      FROM customers
     WHERE email IS NOT NULL
     GROUP BY 1
    HAVING count(*) > 1
)
SELECT '09 customers: duplicate emails' AS section,
       count(*)                          AS groups,
       sum(n)                            AS rows_involved,
       sum(n) - count(*)                 AS surplus_rows,
       count(*) FILTER (WHERE names = 1) AS groups_same_name,
       count(*) FILTER (WHERE names > 1) AS groups_different_names,
       (SELECT count(*) FROM customers)  AS total_customer_rows
  FROM g;


-- 10 ---------------------------------------------------------------
-- Duplicates vs top-100: real people missing from a per-row ranking
WITH spend AS (
    SELECT customer_id, sum(total_amount) AS s
      FROM orders
     WHERE lower(trim(status)) IN ('completed','complete')
     GROUP BY customer_id
),
top_by_row AS (
    SELECT customer_id FROM spend ORDER BY s DESC LIMIT 100
),
by_email AS (
    SELECT lower(trim(c.email)) AS e, sum(sp.s) AS s
      FROM spend sp
      JOIN customers c USING (customer_id)
     WHERE c.email IS NOT NULL
     GROUP BY 1
),
top_by_email AS (
    SELECT e FROM by_email ORDER BY s DESC LIMIT 100
)
SELECT '10 customers: top-100 impact' AS section,
       count(*) AS real_people_missing_from_naive_top100
  FROM top_by_email t
 WHERE NOT EXISTS (SELECT 1
                     FROM top_by_row r
                     JOIN customers c USING (customer_id)
                    WHERE lower(trim(c.email)) = t.e);


-- 11 ---------------------------------------------------------------
-- Negative stock: which products, and how many units oversold
SELECT '11 products: negative stock' AS section,
       product_id, product_name, stock_quantity,
       sum(stock_quantity) OVER () AS total_units_below_zero
  FROM products
 WHERE stock_quantity < 0
 ORDER BY stock_quantity;


-- 12 ---------------------------------------------------------------
-- Stock vs inventory log: direction, size, overlap, totals
WITH l AS (
    SELECT product_id, sum(change_qty) AS log_balance
      FROM inventory_log
     GROUP BY product_id
)
SELECT '12 stock vs log' AS section,
       count(*)                                                 AS products_mismatched,
       count(*) FILTER (WHERE p.stock_quantity > l.log_balance) AS table_higher_than_log,
       count(*) FILTER (WHERE p.stock_quantity < l.log_balance) AS table_lower_than_log,
       sum(abs(p.stock_quantity - l.log_balance))               AS absolute_unit_gap,
       count(*) FILTER (WHERE p.stock_quantity < 0)             AS also_negative,
       count(*) FILTER (WHERE (p.stock_quantity < 10) <> (l.log_balance < 10)) AS low_stock_flag_flips,
       (SELECT sum(stock_quantity) FROM products)               AS total_stock_table,
       (SELECT sum(change_qty)     FROM inventory_log)          AS total_stock_log
  FROM products p
  JOIN l ON l.product_id = p.product_id
 WHERE p.stock_quantity <> l.log_balance;


-- 13 ---------------------------------------------------------------
-- What correction / stock_take notes look like (auditability)
SELECT '13 log: correction notes' AS section,
       reason, change_qty, note, created_at
  FROM inventory_log
 WHERE reason IN ('stock_take', 'correction')
 ORDER BY created_at DESC
 LIMIT 10;


-- 14 ---------------------------------------------------------------
-- Inventory log rows for products that no longer exist
SELECT '14 log: missing products' AS section,
       il.reason,
       count(*)                     AS rows,
       count(DISTINCT il.product_id) AS products,
       sum(il.change_qty)           AS units,
       min(il.created_at)           AS earliest,
       max(il.created_at)           AS latest
  FROM inventory_log il
  LEFT JOIN products p ON p.product_id = il.product_id
 WHERE il.product_id IS NOT NULL
   AND p.product_id IS NULL
 GROUP BY il.reason;


-- 15 ---------------------------------------------------------------
-- Orphan category: what a root-down rollup would never see
WITH RECURSIVE cut_off AS (
    SELECT ch.category_id, ch.category_name, ch.parent_id, 1 AS depth
      FROM categories ch
      LEFT JOIN categories pa ON pa.category_id = ch.parent_id
     WHERE ch.parent_id IS NOT NULL
       AND pa.category_id IS NULL
    UNION ALL
    SELECT c.category_id, c.category_name, c.parent_id, co.depth + 1
      FROM categories c
      JOIN cut_off co ON c.parent_id = co.category_id
     WHERE co.depth < 20                          -- guard against cycles
)
SELECT '15 categories: orphan subtree' AS section,
       (SELECT string_agg(category_name || ' (id ' || category_id || ', parent ' || parent_id || ')', '; ')
          FROM cut_off WHERE depth = 1)                                                      AS orphan_category,
       (SELECT count(*) FROM cut_off)                                                        AS categories_cut_off,
       (SELECT count(*) FROM products WHERE category_id IN (SELECT category_id FROM cut_off)) AS products_cut_off,
       (SELECT count(*) FROM products WHERE category_id IN (SELECT category_id FROM cut_off)
                                        AND stock_quantity < 10)                             AS low_stock_products_cut_off;


-- 16 ---------------------------------------------------------------
-- Trail completeness: units ordered, by status meaning, vs units logged as sales
SELECT '16 trail: units by status' AS section,
       CASE lower(trim(o.status))
            WHEN 'complete' THEN 'completed'
            WHEN 'canceled' THEN 'cancelled'
            ELSE lower(trim(o.status))
       END                                                         AS meaning,
       sum(oi.quantity)                                            AS units_ordered,
       (SELECT -sum(change_qty) FROM inventory_log WHERE reason = 'sale') AS units_logged_as_sale_all_statuses
  FROM order_items oi
  JOIN orders o USING (order_id)
 GROUP BY 2
 ORDER BY units_ordered DESC;
