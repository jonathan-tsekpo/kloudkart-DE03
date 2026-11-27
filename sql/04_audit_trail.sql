-- =====================================================================
-- audit_trail.sql — Nana's requirement 4: proof of every stock movement
-- Run AFTER schema_changes.sql and BEFORE place_order.sql.
--
-- Design:
--   * A TRIGGER on products writes an inventory_log row for EVERY change
--     to stock_quantity — whoever makes it, including a manual UPDATE in
--     a terminal. This is what a trigger is genuinely good for: a reaction
--     that cannot be forgotten. (It does NOT prevent overselling — that is
--     place_order's conditional UPDATE.)
--   * Callers that know WHY stock changed (place_order, record_stock_movement)
--     set a transaction-local reason and note first; anything else is
--     logged as 'manual_update' with the database user's name.
--   * record_stock_movement() is the one sanctioned way to restock, return,
--     write off damage, correct or stock-take — never below zero, always
--     with a reason, a note required for corrections and damage.
--   * New constraints are NOT VALID: they apply to new rows only, so the
--     historical log (with notes like '??') is kept exactly as found.
-- =====================================================================

-- 1. A fixed vocabulary for reasons, and a note required where it matters
ALTER TABLE inventory_log
  ADD CONSTRAINT inventory_log_reason_valid
  CHECK (reason IN ('sale','restock','return','correction','damage','stock_take','manual_update'))
  NOT VALID;

ALTER TABLE inventory_log
  ADD CONSTRAINT inventory_log_note_required
  CHECK (reason NOT IN ('correction','damage','manual_update')
         OR (note IS NOT NULL AND trim(note) <> ''))
  NOT VALID;


-- 2. The trigger: every stock change leaves a row
CREATE OR REPLACE FUNCTION log_stock_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO inventory_log (product_id, change_qty, reason, created_at, note)
    VALUES (
        NEW.product_id,
        NEW.stock_quantity - OLD.stock_quantity,
        coalesce(nullif(current_setting('kloudkart.stock_reason', true), ''), 'manual_update'),
        now(),
        coalesce(nullif(current_setting('kloudkart.stock_note', true), ''),
                 'direct UPDATE of products.stock_quantity by ' || current_user)
    );
    RETURN NEW;
END
$$;

DROP TRIGGER IF EXISTS products_stock_audit ON products;
CREATE TRIGGER products_stock_audit
AFTER UPDATE OF stock_quantity ON products
FOR EACH ROW
WHEN (OLD.stock_quantity IS DISTINCT FROM NEW.stock_quantity)
EXECUTE FUNCTION log_stock_change();


-- 3. The sanctioned way to move stock for anything other than a sale
CREATE OR REPLACE FUNCTION record_stock_movement(
    p_product_id  bigint,
    p_change      integer,      -- positive = in (restock, return), negative = out
    p_reason      text,         -- restock | return | correction | damage | stock_take
    p_note        text
) RETURNS TABLE (success boolean, new_stock integer, message text)
LANGUAGE plpgsql
AS $$
DECLARE
    v_new_stock integer;
    v_rows      integer;
BEGIN
    IF p_reason NOT IN ('restock','return','correction','damage','stock_take') THEN
        RETURN QUERY SELECT false, NULL::integer,
            'invalid reason: use restock, return, correction, damage or stock_take'::text;
        RETURN;
    END IF;

    IF p_reason IN ('correction','damage') AND (p_note IS NULL OR trim(p_note) = '') THEN
        RETURN QUERY SELECT false, NULL::integer, 'a note is required for corrections and damage'::text;
        RETURN;
    END IF;

    PERFORM set_config('kloudkart.stock_reason', p_reason, true);
    PERFORM set_config('kloudkart.stock_note', coalesce(p_note, ''), true);

    UPDATE products p
       SET stock_quantity = p.stock_quantity + p_change
     WHERE p.product_id = p_product_id
       AND p.stock_quantity + p_change >= 0          -- never below zero
    RETURNING p.stock_quantity INTO v_new_stock;
    GET DIAGNOSTICS v_rows = ROW_COUNT;   -- capture NOW: PERFORM below resets FOUND

    PERFORM set_config('kloudkart.stock_reason', '', true);
    PERFORM set_config('kloudkart.stock_note', '', true);

    IF v_rows = 0 THEN
        IF EXISTS (SELECT 1 FROM products p WHERE p.product_id = p_product_id) THEN
            RETURN QUERY SELECT false, NULL::integer, 'refused: stock would go below zero'::text;
        ELSE
            RETURN QUERY SELECT false, NULL::integer, 'unknown product'::text;
        END IF;
        RETURN;
    END IF;

    RETURN QUERY SELECT true, v_new_stock, 'movement recorded'::text;
END
$$;


-- 4. The trail an auditor walks: every movement, with a running balance
CREATE OR REPLACE VIEW stock_audit_trail AS
SELECT il.log_id,
       il.created_at,
       il.product_id,
       coalesce(p.product_name, '(deleted product)')                 AS product_name,
       il.reason,
       il.change_qty,
       sum(il.change_qty) OVER (PARTITION BY il.product_id
                                ORDER BY il.created_at, il.log_id
                                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                                                                     AS balance_by_log,
       il.note
  FROM inventory_log il
  LEFT JOIN products p ON p.product_id = il.product_id;


-- 5. Where the stock record and the trail disagree (finding #3)
CREATE OR REPLACE VIEW stock_reconciliation AS
SELECT p.product_id,
       p.product_name,
       p.stock_quantity                         AS stock_in_products,
       coalesce(l.log_balance, 0)               AS stock_by_log,
       p.stock_quantity - coalesce(l.log_balance, 0) AS difference
  FROM products p
  LEFT JOIN (SELECT product_id, sum(change_qty) AS log_balance
               FROM inventory_log GROUP BY product_id) l
         ON l.product_id = p.product_id
 WHERE p.stock_quantity IS DISTINCT FROM coalesce(l.log_balance, 0);
