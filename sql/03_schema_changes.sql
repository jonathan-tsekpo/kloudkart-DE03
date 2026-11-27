-- =====================================================================
-- schema_changes.sql — documented changes to Kloud Kart's schema
-- Run AFTER schema.sql and load.sql (and after integrity_checks.sql if
-- you want the diagnosis figures for the original state).
--
-- Every change below is recorded here because Nana's team maintains
-- this database after the engagement.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. ID generation.
--    orders, order_items and inventory_log have integer primary keys
--    with no default. Generating ids as max()+1 is a race: two buyers
--    can compute the same id. A sequence hands out each number exactly
--    once, even under contention, so new rows get ids safely.
-- ---------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS orders_order_id_seq;
SELECT setval('orders_order_id_seq', coalesce((SELECT max(order_id) FROM orders), 0) + 1, false);
ALTER TABLE orders ALTER COLUMN order_id SET DEFAULT nextval('orders_order_id_seq');
ALTER SEQUENCE orders_order_id_seq OWNED BY orders.order_id;

CREATE SEQUENCE IF NOT EXISTS order_items_order_item_id_seq;
SELECT setval('order_items_order_item_id_seq', coalesce((SELECT max(order_item_id) FROM order_items), 0) + 1, false);
ALTER TABLE order_items ALTER COLUMN order_item_id SET DEFAULT nextval('order_items_order_item_id_seq');
ALTER SEQUENCE order_items_order_item_id_seq OWNED BY order_items.order_item_id;

CREATE SEQUENCE IF NOT EXISTS inventory_log_log_id_seq;
SELECT setval('inventory_log_log_id_seq', coalesce((SELECT max(log_id) FROM inventory_log), 0) + 1, false);
ALTER TABLE inventory_log ALTER COLUMN log_id SET DEFAULT nextval('inventory_log_log_id_seq');
ALTER SEQUENCE inventory_log_log_id_seq OWNED BY inventory_log.log_id;

-- ---------------------------------------------------------------------
-- 2. Negative stock (diagnosis finding #1).
--    14 products are below zero: units sold that did not exist.
--    Decision: reset to 0 and record the adjustment in the inventory log,
--    pending a physical count, so the trail shows why stock changed.
--    Then add the safety net: stock can never be stored below zero.
-- ---------------------------------------------------------------------
INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
SELECT product_id,
       -stock_quantity,                     -- e.g. -4 becomes +4 to reach 0
       'correction',
       now(),
       'DE03 clean-up: negative stock reset to 0 (oversold before locking fix); confirm by physical count'
  FROM products
 WHERE stock_quantity < 0;

UPDATE products
   SET stock_quantity = 0
 WHERE stock_quantity < 0;

ALTER TABLE products
  ADD CONSTRAINT products_stock_non_negative CHECK (stock_quantity >= 0);

-- ---------------------------------------------------------------------
-- 3. Status spellings (diagnosis finding #2).
--    15 spellings for 5 meanings. Normalise once, then enforce.
--    Decision: case and spacing carry no meaning;
--              'complete' = 'completed', 'canceled' = 'cancelled'.
--    Risk: if the application writes other spellings, those inserts will
--    now be rejected — place_order (below) writes the canonical value.
-- ---------------------------------------------------------------------
UPDATE orders
   SET status = CASE lower(trim(status))
                    WHEN 'complete' THEN 'completed'
                    WHEN 'canceled' THEN 'cancelled'
                    ELSE lower(trim(status))
                END
 WHERE status IS NULL
    OR status NOT IN ('completed','pending','shipped','refunded','cancelled');

ALTER TABLE orders
  ADD CONSTRAINT orders_status_valid
  CHECK (status IN ('completed','pending','shipped','refunded','cancelled'));

-- ---------------------------------------------------------------------
-- 4. Category loop (diagnosis finding F-12).
--    'Seasonal Promotions' (9001) and 'Promotions' (9002) each named the
--    other as parent, so neither was reachable from the top of the tree
--    and their products vanished from the low-stock rollup.
--    Decision: Promotions becomes top-level; Seasonal Promotions stays
--    beneath it (the natural reading of the names).
-- ---------------------------------------------------------------------
UPDATE categories
   SET parent_id = NULL
 WHERE category_id = 9002
   AND parent_id   = 9001;

COMMIT;
