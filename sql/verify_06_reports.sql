-- 1. One row per customer with a completed order             expect 38036
SELECT count(*) AS customers_in_report FROM monday_customer_report;

-- 2. The report adds up to the orders it came from           expect the two numbers equal (339609366.03)
SELECT (SELECT sum(total_spent)  FROM monday_customer_report)          AS report_total,
       (SELECT sum(total_amount) FROM orders WHERE status = 'completed') AS orders_total;

-- 3. The 12-month window                                     expect 2025-09 to 2026-08
SELECT DISTINCT window_start_month, window_end_month FROM monday_customer_report;

-- 4. The 12 monthly columns add up to the trailing total     expect 0 mismatches
SELECT count(*) AS monthly_mismatches FROM monday_customer_report
 WHERE m01+m02+m03+m04+m05+m06+m07+m08+m09+m10+m11+m12 <> spend_trailing_12m;

-- 5. Top 100                                                 expect 100 (more only if tied at 100th)
SELECT count(*) AS top_100_rows FROM monday_customer_report WHERE in_top_100;

-- 6. Each customer's last running total = their total spent  expect 0 mismatches
WITH last_order AS (
    SELECT DISTINCT ON (customer_id) customer_id, running_total
      FROM monday_report_orders
     ORDER BY customer_id, order_number DESC
)
SELECT count(*) AS running_total_mismatches
  FROM last_order l JOIN monday_customer_report r USING (customer_id)
 WHERE l.running_total <> r.total_spent;

-- 7. Orders whose customer is missing are kept, not dropped  expect total 388780.89
SELECT count(*) AS unknown_customer_ids, sum(total_spent) AS their_spend
  FROM monday_customer_report WHERE customer_name = '(unknown customer)';

-- 8. Rollup double-count test                                expect the two numbers equal
SELECT (SELECT sum(low_stock_beneath) FROM low_stock_rollup WHERE depth = 1) AS sum_of_top_level,
       (SELECT count(*) FROM products p
          JOIN categories c ON c.category_id = p.category_id
         WHERE p.stock_quantity < 10)                                       AS plain_low_stock_total;

-- 9. How deep the tree really is, and the top level
SELECT max(depth) AS deepest_level FROM low_stock_rollup;
SELECT path, products_beneath, low_stock_beneath, out_of_stock_beneath
  FROM low_stock_rollup WHERE depth = 1 ORDER BY path;

-- 10. A sample of the deepest paths
SELECT path, low_stock_beneath FROM low_stock_rollup
 WHERE depth = (SELECT max(depth) FROM low_stock_rollup)
 ORDER BY low_stock_beneath DESC LIMIT 5;