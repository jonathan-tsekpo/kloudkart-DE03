-- 1. A normal order
SELECT * FROM place_order((SELECT min(customer_id) FROM customers), 5391, 1);

-- 2. The order and its line were written together
SELECT o.order_id, o.status, o.total_amount, oi.quantity, oi.unit_price
  FROM orders o JOIN order_items oi USING (order_id)
 WHERE o.order_id = (SELECT max(order_id) FROM orders);

-- 3. The trigger recorded the sale with its order number
SELECT reason, change_qty, note
  FROM stock_audit_trail
 WHERE product_id = 5391
 ORDER BY created_at DESC, log_id DESC
 LIMIT 1;

-- 4. More than exists
SELECT * FROM place_order((SELECT min(customer_id) FROM customers), 5391, 999);

-- 5. Customer doesn't exist
SELECT * FROM place_order(1, 5391, 1);

-- 6. Quantity of zero
SELECT * FROM place_order((SELECT min(customer_id) FROM customers), 5391, 0);

-- 7. Product doesn't exist
SELECT * FROM place_order((SELECT min(customer_id) FROM customers), 999999999, 1);

-- 8. Refusals left stock untouched (expect 17: 18 minus the one sale in check 1)
SELECT product_id, stock_quantity FROM products WHERE product_id = 5391;