-- 1. A restock through the approved routine
SELECT * FROM record_stock_movement(5391, 20, 'restock', 'supplier delivery 27 Nov');

-- 2. A correction with no note is refused
SELECT * FROM record_stock_movement(5391, -1, 'correction', '');

-- 3. Stock can't be taken below zero
SELECT * FROM record_stock_movement(5391, -999, 'damage', 'water damage');

-- 4. An unknown reason is refused
SELECT * FROM record_stock_movement(5391, 5, 'gift', 'free sample');

-- 5. Someone edits stock by hand
UPDATE products SET stock_quantity = stock_quantity - 2 WHERE product_id = 5391;

-- 6. The trail for that product, newest first
SELECT log_id, reason, change_qty, balance_by_log, note
  FROM stock_audit_trail
 WHERE product_id = 5391
 ORDER BY created_at DESC, log_id DESC
 LIMIT 4;

-- 7. A badly-spelled reason can't be written to the log (expect ERROR)
INSERT INTO inventory_log (product_id, change_qty, reason, created_at)
VALUES (5391, 1, 'Sale', now());

-- 8. Products where stock and log still disagree
SELECT count(*) FROM stock_reconciliation;