-- =====================================================================
-- place_order.sql — Kloud Kart order placement under contention
-- Run AFTER schema_changes.sql and audit_trail.sql.
--
-- Contract (fixed by race_test.py):
--   place_order(p_customer_id bigint, p_product_id bigint, p_quantity integer)
--   RETURNS TABLE (success boolean, order_id bigint, message text)
--
-- Mechanism: READ COMMITTED (PostgreSQL's default) + ONE conditional,
-- atomic UPDATE on the product row.
--   * The UPDATE takes a row lock on the product. A second buyer for the
--     same product WAITS at that UPDATE until the first transaction ends.
--   * When it resumes, PostgreSQL re-checks the WHERE clause against the
--     NEW stock value. If there is no longer enough stock, the UPDATE
--     matches 0 rows and the buyer is told "out of stock".
--   * Nothing reads stock, decides in a variable, and writes a computed
--     number back — that read-then-write pattern oversold the product.
--   * Read Committed raises no serialization failures, so no retry loop
--     is needed and no contention error can reach the client.
--
-- Audit trail: the products_stock_audit trigger (audit_trail.sql) writes
-- the 'sale' movement when the UPDATE succeeds, labelled with this order.
--
-- Atomicity: the function runs inside the caller's single transaction.
-- Stock decrement, order, order line and movement commit together or
-- not at all.
-- =====================================================================

CREATE OR REPLACE FUNCTION place_order(
    p_customer_id  bigint,
    p_product_id   bigint,
    p_quantity     integer
) RETURNS TABLE (
    success   boolean,
    order_id  bigint,
    message   text
)
LANGUAGE plpgsql
AS $$
#variable_conflict use_column
DECLARE
    v_price     numeric(12,2);
    v_order_id  integer;
    v_rows      integer;
BEGIN
    -- 1. Cheap validation BEFORE taking any lock (keeps the lock short).
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RETURN QUERY SELECT false, NULL::bigint, 'invalid quantity: must be at least 1'::text;
        RETURN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM customers c WHERE c.customer_id = p_customer_id) THEN
        RETURN QUERY SELECT false, NULL::bigint, 'unknown customer'::text;
        RETURN;
    END IF;

    -- 2. Reserve an order number and tell the audit trigger why stock moves.
    --    (A refused order leaves a gap in the numbering — harmless.)
    v_order_id := nextval('orders_order_id_seq');
    PERFORM set_config('kloudkart.stock_reason', 'sale', true);
    PERFORM set_config('kloudkart.stock_note', 'order ' || v_order_id, true);

    -- 3. THE GUARANTEE: decrement only if enough stock exists, in one
    --    statement. Concurrent buyers queue here on the row lock.
    UPDATE products p
       SET stock_quantity = p.stock_quantity - p_quantity
     WHERE p.product_id     = p_product_id
       AND p.stock_quantity >= p_quantity
    RETURNING p.price INTO v_price;
    GET DIAGNOSTICS v_rows = ROW_COUNT;   -- capture NOW: PERFORM below resets FOUND

    PERFORM set_config('kloudkart.stock_reason', '', true);
    PERFORM set_config('kloudkart.stock_note', '', true);

    IF v_rows = 0 THEN
        IF EXISTS (SELECT 1 FROM products p WHERE p.product_id = p_product_id) THEN
            RETURN QUERY SELECT false, NULL::bigint, 'out of stock'::text;
        ELSE
            RETURN QUERY SELECT false, NULL::bigint, 'unknown product'::text;
        END IF;
        RETURN;
    END IF;

    -- 4. Record the order. Same transaction as the decrement.
    --    Decision: new orders start as 'pending' (paid/fulfilled later).
    INSERT INTO orders (order_id, customer_id, order_date, status, total_amount)
    VALUES (v_order_id, p_customer_id, now(), 'pending', v_price * p_quantity);

    INSERT INTO order_items (order_item_id, order_id, product_id, quantity, unit_price)
    VALUES (nextval('order_items_order_item_id_seq'), v_order_id, p_product_id, p_quantity, v_price);

    RETURN QUERY SELECT true, v_order_id::bigint, 'order placed'::text;
END
$$;

COMMENT ON FUNCTION place_order(bigint, bigint, integer) IS
'Places a single-product order. Conditional atomic decrement under READ COMMITTED: '
'exactly one buyer gets the last unit; others get "out of stock". '
'Guarantee holds only if every stock decrement goes through this function or '
'record_stock_movement() (both decrement conditionally in one UPDATE).';
