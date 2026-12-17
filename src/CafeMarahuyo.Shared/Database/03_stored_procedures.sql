-- =====================================================================
--  CAFE MARAHUYO  |  03_stored_procedures.sql
--  A STORED PROCEDURE (SP) is a named block of SQL saved in the database.
--  The app runs it with CALL and passes the values as parameters:
--      CALL sp_stock_in(5, 10, '2027-01-31', 'Delivery', 1);
--
--  Rule of the system:  every INSERT, UPDATE and DELETE goes through an SP.
--  Naming:  p_ = parameter (input), v_ = variable (used inside the SP).
--  INOUT parameters send a value back to the app (for example the new id).
--  RAISE EXCEPTION stops the SP, undoes its changes, and sends the message
--  to the app, which shows it on screen.
--
--  Applied once by the EF Core migration "AddConstraintsViewsAndProcedures".
-- =====================================================================


-- ============================ USERS ===================================

-- sp_register_user: creates a user account.
-- The app hashes the password (BCrypt) first, so the database never sees the plain password.
CREATE OR REPLACE PROCEDURE sp_register_user(
    p_username      varchar,
    p_password_hash varchar,
    p_display_name  varchar,
    p_role          varchar,
    INOUT p_user_id int DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE username = p_username) THEN
        RAISE EXCEPTION 'Username already exists' USING ERRCODE = 'unique_violation';
    END IF;

    INSERT INTO users (username, password_hash, display_name, role)
    VALUES (p_username, p_password_hash, p_display_name, COALESCE(p_role, 'staff'))
    RETURNING id INTO p_user_id;
END;
$$;


-- sp_delete_user: deletes a user account with three safety checks.
CREATE OR REPLACE PROCEDURE sp_delete_user(
    p_user_id         int,
    p_current_user_id int)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'no_data_found';
    END IF;

    IF p_user_id = p_current_user_id THEN
        RAISE EXCEPTION 'Cannot delete your own account';
    END IF;

    IF EXISTS (SELECT 1 FROM transactions WHERE performed_by = p_user_id) THEN
        RAISE EXCEPTION 'Cannot delete this user because they already recorded inventory transactions';
    END IF;

    DELETE FROM users WHERE id = p_user_id;
END;
$$;


-- ============================ INVENTORY ===============================

-- sp_add_inventory_item: creates an item, its first batch, and the "Initial stock entry" log.
CREATE OR REPLACE PROCEDURE sp_add_inventory_item(
    p_name            varchar,
    p_category_id     int,
    p_quantity        int,
    p_unit            varchar,
    p_cost_per_unit   numeric,
    p_min_stock_level int,
    p_expiration_date date,
    p_description     text,
    p_user_id         int,
    INOUT p_item_id   int DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE
    v_batch_id int;
BEGIN
    -- 1. The name must be unique (not case-sensitive)
    IF EXISTS (SELECT 1 FROM inventory_items WHERE lower(name) = lower(p_name)) THEN
        RAISE EXCEPTION 'An item with the name ''%'' already exists.', p_name
            USING ERRCODE = 'unique_violation';
    END IF;

    -- 2. Save the item (created_at and updated_at use their DEFAULT now())
    INSERT INTO inventory_items (name, category_id, quantity, unit, cost_per_unit, min_stock_level, description)
    VALUES (p_name, p_category_id, p_quantity, p_unit, p_cost_per_unit, p_min_stock_level, p_description)
    RETURNING id INTO p_item_id;

    -- 3. Save the first batch (only if there is stock)
    IF p_quantity > 0 THEN
        INSERT INTO inventory_batches (item_id, quantity, expiration_date)
        VALUES (p_item_id, p_quantity, p_expiration_date)
        RETURNING id INTO v_batch_id;
    END IF;

    -- 4. Log the starting stock
    INSERT INTO transactions (item_id, batch_id, type, quantity, previous_quantity, new_quantity, notes, performed_by)
    VALUES (p_item_id, v_batch_id, 'stock_in', p_quantity, 0, p_quantity, 'Initial stock entry', p_user_id);
END;
$$;


-- sp_update_inventory_item: edits item details. A NULL parameter means "keep the current value".
-- (Quantity is not edited here; it only changes through sp_stock_in / sp_stock_out.)
CREATE OR REPLACE PROCEDURE sp_update_inventory_item(
    p_item_id         int,
    p_name            varchar,
    p_category_id     int,
    p_unit            varchar,
    p_cost_per_unit   numeric,
    p_min_stock_level int,
    p_description     text)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM inventory_items
               WHERE lower(name) = lower(p_name) AND id <> p_item_id) THEN
        RAISE EXCEPTION 'An item with the name ''%'' already exists.', p_name
            USING ERRCODE = 'unique_violation';
    END IF;

    UPDATE inventory_items
    SET    name            = COALESCE(p_name, name),
           category_id     = COALESCE(p_category_id, category_id),
           unit            = COALESCE(p_unit, unit),
           cost_per_unit   = COALESCE(p_cost_per_unit, cost_per_unit),
           min_stock_level = COALESCE(p_min_stock_level, min_stock_level),
           description     = COALESCE(p_description, description),
           updated_at      = now()
    WHERE  id = p_item_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_delete_inventory_item: deletes an item.
-- Its batches and transaction logs are removed too (FOREIGN KEY ... ON DELETE CASCADE).
CREATE OR REPLACE PROCEDURE sp_delete_inventory_item(
    p_item_id int)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM product_ingredients WHERE inventory_item_id = p_item_id) THEN
        RAISE EXCEPTION 'This item is used in a product recipe. Remove it from the recipe first.';
    END IF;

    DELETE FROM inventory_items WHERE id = p_item_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_stock_in: adds stock to an item.
-- Stock with the same expiration date goes into the same batch; otherwise a new batch is made.
CREATE OR REPLACE PROCEDURE sp_stock_in(
    p_item_id         int,
    p_quantity        int,
    p_expiration_date date,
    p_notes           text,
    p_user_id         int)
LANGUAGE plpgsql AS $$
DECLARE
    v_old_qty  int;
    v_batch_id int;
BEGIN
    -- 1. Check the input and read the current quantity
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Valid whole number quantity is required';
    END IF;

    SELECT quantity INTO v_old_qty FROM inventory_items WHERE id = p_item_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found' USING ERRCODE = 'no_data_found';
    END IF;

    -- 2. Find a batch with the same expiration date (two NULLs count as the same)
    SELECT id INTO v_batch_id
    FROM   inventory_batches
    WHERE  item_id = p_item_id
      AND  expiration_date::date IS NOT DISTINCT FROM p_expiration_date
    LIMIT 1;

    -- 3. Add to that batch, or create a new one
    IF v_batch_id IS NULL THEN
        INSERT INTO inventory_batches (item_id, quantity, expiration_date)
        VALUES (p_item_id, p_quantity, p_expiration_date)
        RETURNING id INTO v_batch_id;
    ELSE
        UPDATE inventory_batches
        SET    quantity = quantity + p_quantity, updated_at = now()
        WHERE  id = v_batch_id;
    END IF;

    -- 4. Update the item total and log the movement
    UPDATE inventory_items
    SET    quantity = v_old_qty + p_quantity, updated_at = now()
    WHERE  id = p_item_id;

    INSERT INTO transactions (item_id, batch_id, type, quantity, previous_quantity, new_quantity, notes, performed_by)
    VALUES (p_item_id, v_batch_id, 'stock_in', p_quantity, v_old_qty, v_old_qty + p_quantity,
            COALESCE(p_notes, ''), p_user_id);
END;
$$;


-- sp_stock_out: removes stock using FIFO (First In, First Out):
-- the batch that expires first is used first; batches without an expiration date are used last.
CREATE OR REPLACE PROCEDURE sp_stock_out(
    p_item_id  int,
    p_quantity int,
    p_notes    text,
    p_user_id  int)
LANGUAGE plpgsql AS $$
DECLARE
    v_old_qty   int;
    v_remaining int := p_quantity;   -- how much we still need to take
    v_take      int;                 -- how much we take from the current batch
    b           record;              -- the current batch in the loop
BEGIN
    -- 1. Check the input and the available stock
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Valid whole number quantity is required';
    END IF;

    SELECT quantity INTO v_old_qty FROM inventory_items WHERE id = p_item_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Item not found' USING ERRCODE = 'no_data_found';
    END IF;

    IF p_quantity > v_old_qty THEN
        RAISE EXCEPTION 'Insufficient stock';
    END IF;

    -- 2. Take from the batches, earliest expiration first
    FOR b IN SELECT id, quantity
             FROM   inventory_batches
             WHERE  item_id = p_item_id AND quantity > 0
             ORDER  BY expiration_date NULLS LAST, id
    LOOP
        EXIT WHEN v_remaining = 0;
        v_take := LEAST(b.quantity, v_remaining);

        UPDATE inventory_batches
        SET    quantity = quantity - v_take, updated_at = now()
        WHERE  id = b.id;

        v_remaining := v_remaining - v_take;
    END LOOP;

    -- 3. Remove empty batches
    DELETE FROM inventory_batches WHERE item_id = p_item_id AND quantity = 0;

    -- 4. Update the item total and log the movement
    UPDATE inventory_items
    SET    quantity = v_old_qty - p_quantity, updated_at = now()
    WHERE  id = p_item_id;

    INSERT INTO transactions (item_id, type, quantity, previous_quantity, new_quantity, notes, performed_by)
    VALUES (p_item_id, 'stock_out', p_quantity, v_old_qty, v_old_qty - p_quantity,
            COALESCE(p_notes, 'FIFO Deduction'), p_user_id);
END;
$$;


-- ============================ POS MENU ================================

-- sp_add_product: adds a menu product and writes an "Add" entry to the product archive.
CREATE OR REPLACE PROCEDURE sp_add_product(
    p_name             varchar,
    p_category_name    text,
    p_price            numeric,
    p_image_url        varchar,
    p_description      text,
    p_performed_by     varchar,
    INOUT p_product_id int DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM products WHERE lower(name) = lower(p_name)) THEN
        RAISE EXCEPTION 'A product named ''%'' already exists', p_name USING ERRCODE = 'unique_violation';
    END IF;

    INSERT INTO products (name, category_name, price, image_url, description)
    VALUES (p_name, p_category_name, p_price, p_image_url, p_description)
    RETURNING id INTO p_product_id;

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Add', p_name, p_performed_by,
            'Added to ' || p_category_name || ' at ₱' || to_char(p_price, 'FM999999990.00'));
END;
$$;


-- sp_update_product: edits a menu product and writes an "Edit" entry to the product archive.
-- A NULL image URL keeps the current image.
CREATE OR REPLACE PROCEDURE sp_update_product(
    p_product_id    int,
    p_name          varchar,
    p_category_name text,
    p_price         numeric,
    p_is_available  boolean,
    p_description   text,
    p_image_url     varchar,
    p_performed_by  varchar)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM products WHERE lower(name) = lower(p_name) AND id <> p_product_id) THEN
        RAISE EXCEPTION 'A product named ''%'' already exists', p_name USING ERRCODE = 'unique_violation';
    END IF;

    UPDATE products
    SET    name          = p_name,
           category_name = p_category_name,
           price         = p_price,
           is_available  = p_is_available,
           description   = p_description,
           image_url     = COALESCE(p_image_url, image_url),
           updated_at    = now()
    WHERE  id = p_product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found' USING ERRCODE = 'no_data_found';
    END IF;

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Edit', p_name, p_performed_by, 'Details updated');
END;
$$;


-- sp_remove_product: hides a product from the POS (soft delete) and writes a "Remove" archive entry.
-- The row is kept so that old orders still show the product name.
CREATE OR REPLACE PROCEDURE sp_remove_product(
    p_product_id   int,
    p_performed_by varchar)
LANGUAGE plpgsql AS $$
DECLARE
    v_name varchar;
BEGIN
    UPDATE products
    SET    is_available = false, updated_at = now()
    WHERE  id = p_product_id
    RETURNING name INTO v_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product not found' USING ERRCODE = 'no_data_found';
    END IF;

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Remove', v_name, p_performed_by, 'Soft deleted from menu');
END;
$$;


-- sp_add_product_ingredient: adds an inventory item to a product's recipe.
CREATE OR REPLACE PROCEDURE sp_add_product_ingredient(
    p_product_id        int,
    p_inventory_item_id int,
    p_quantity_required int)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM products WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product not found' USING ERRCODE = 'no_data_found';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM inventory_items WHERE id = p_inventory_item_id) THEN
        RAISE EXCEPTION 'Inventory item not found' USING ERRCODE = 'no_data_found';
    END IF;

    IF EXISTS (SELECT 1 FROM product_ingredients
               WHERE product_id = p_product_id AND inventory_item_id = p_inventory_item_id) THEN
        RAISE EXCEPTION 'Ingredient already added to this product' USING ERRCODE = 'unique_violation';
    END IF;

    INSERT INTO product_ingredients (product_id, inventory_item_id, quantity_required)
    VALUES (p_product_id, p_inventory_item_id, p_quantity_required);
END;
$$;


-- sp_remove_product_ingredient: removes one line from a product's recipe.
CREATE OR REPLACE PROCEDURE sp_remove_product_ingredient(
    p_product_id    int,
    p_ingredient_id int)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM product_ingredients WHERE id = p_ingredient_id AND product_id = p_product_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ingredient not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_update_size_price: changes the extra price of a cup size (e.g. Large = +20).
CREATE OR REPLACE PROCEDURE sp_update_size_price(
    p_size_id        int,
    p_price_modifier numeric)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE size_modifiers SET price_modifier = p_price_modifier WHERE id = p_size_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Size not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_toggle_size_modifier: shows or hides a cup size in the POS.
CREATE OR REPLACE PROCEDURE sp_toggle_size_modifier(
    p_size_id int)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE size_modifiers SET is_active = NOT is_active WHERE id = p_size_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Size not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_add_addon: adds an add-on (milk, syrup, espresso shot ...) at the end of its category.
CREATE OR REPLACE PROCEDURE sp_add_addon(
    p_category       varchar,
    p_name           varchar,
    p_price          numeric,
    INOUT p_addon_id int DEFAULT NULL)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM add_ons WHERE category = p_category AND name = p_name) THEN
        RAISE EXCEPTION 'The add-on ''%'' already exists in %', p_name, p_category
            USING ERRCODE = 'unique_violation';
    END IF;

    INSERT INTO add_ons (category, name, price, sort_order)
    VALUES (p_category, p_name, p_price,
            (SELECT COALESCE(MAX(sort_order), 0) + 1 FROM add_ons WHERE category = p_category))
    RETURNING id INTO p_addon_id;
END;
$$;


-- sp_update_addon: edits an add-on's category, name and price.
CREATE OR REPLACE PROCEDURE sp_update_addon(
    p_addon_id int,
    p_category varchar,
    p_name     varchar,
    p_price    numeric)
LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM add_ons
               WHERE category = p_category AND name = p_name AND id <> p_addon_id) THEN
        RAISE EXCEPTION 'The add-on ''%'' already exists in %', p_name, p_category
            USING ERRCODE = 'unique_violation';
    END IF;

    UPDATE add_ons
    SET    category = p_category, name = p_name, price = p_price
    WHERE  id = p_addon_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Add-on not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_toggle_addon: shows or hides an add-on in the POS.
CREATE OR REPLACE PROCEDURE sp_toggle_addon(
    p_addon_id int)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE add_ons SET is_active = NOT is_active WHERE id = p_addon_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Add-on not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_delete_addon: deletes an add-on permanently.
-- (Old orders keep their own copy of the add-on name and price, so they are not affected.)
CREATE OR REPLACE PROCEDURE sp_delete_addon(
    p_addon_id int)
LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM add_ons WHERE id = p_addon_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Add-on not found' USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;


-- sp_update_pos_settings: saves the tax rate and the receipt footer.
-- "UPSERT": INSERT the setting, or UPDATE it if the key already exists (pos_settings.key is UNIQUE).
CREATE OR REPLACE PROCEDURE sp_update_pos_settings(
    p_tax_rate       numeric,
    p_receipt_footer text)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_tax_rate < 0 OR p_tax_rate > 100 THEN
        RAISE EXCEPTION 'Tax rate must be between 0 and 100';
    END IF;

    INSERT INTO pos_settings (key, value) VALUES ('tax_rate', p_tax_rate::text)
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

    INSERT INTO pos_settings (key, value) VALUES ('receipt_footer', COALESCE(p_receipt_footer, ''))
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
END;
$$;


-- ============================ ORDERS (checkout) =======================
-- The app runs these four SPs inside ONE database transaction when the cashier clicks Checkout:
--   1. sp_create_order            -> creates the order header and its order number
--   2. sp_add_order_item          -> once for every item in the cart
--   3. sp_finalize_order          -> computes discount, tax, total and change
--   4. sp_deduct_stock_for_order  -> deducts the recipe ingredients from inventory
-- If any step fails, the whole checkout is cancelled (ROLLBACK).

-- sp_create_order: creates an empty order and returns its id and number (ORD-YYYYMMDD-0001).
CREATE OR REPLACE PROCEDURE sp_create_order(
    p_order_type         varchar,
    p_payment_mode       varchar,
    p_cashier_name       varchar,
    INOUT p_order_id     int     DEFAULT NULL,
    INOUT p_order_number varchar DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE
    v_prefix varchar := 'ORD-' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDD');
    v_count  int;
BEGIN
    -- Order number = today's date + (number of orders today + 1)
    SELECT COUNT(*) INTO v_count FROM orders WHERE order_number LIKE v_prefix || '-%';
    p_order_number := v_prefix || '-' || lpad((v_count + 1)::text, 4, '0');

    -- Amounts start at 0 (DEFAULT) and are filled in by sp_finalize_order
    INSERT INTO orders (order_number, order_type, payment_mode, cashier_name, receipt_footer)
    VALUES (p_order_number, p_order_type, p_payment_mode, p_cashier_name,
            (SELECT value FROM pos_settings WHERE key = 'receipt_footer'))
    RETURNING id INTO p_order_id;
END;
$$;


-- sp_add_order_item: adds one cart item to the order.
-- Prices are read from the database (not from the browser), so they cannot be tampered with.
CREATE OR REPLACE PROCEDURE sp_add_order_item(
    p_order_id    int,
    p_product_id  int,
    p_quantity    int,
    p_size        varchar,
    p_temperature varchar,
    p_ice_level   varchar,
    p_sugar_level varchar,
    p_addon_ids   int[])
LANGUAGE plpgsql AS $$
DECLARE
    v_price        numeric;
    v_size_price   numeric;
    v_addons_total numeric;
    v_addons_json  text;
BEGIN
    -- 1. The product must exist and be available
    SELECT price INTO v_price FROM products WHERE id = p_product_id AND is_available = true;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product ID % is unavailable.', p_product_id;
    END IF;

    -- 2. Extra price of the chosen size (0 if no size)
    SELECT price_modifier INTO v_size_price FROM size_modifiers WHERE size_name = p_size;
    v_size_price := COALESCE(v_size_price, 0);

    -- 3. Total price of the chosen add-ons, plus a copy of them for the receipt
    SELECT COALESCE(SUM(price), 0),
           json_agg(json_build_object('addOnId', id, 'name', name, 'price', price) ORDER BY id)::text
    INTO   v_addons_total, v_addons_json
    FROM   add_ons
    WHERE  id = ANY (p_addon_ids);

    -- 4. Save the line: subtotal = (product price + size price + add-ons) x quantity
    INSERT INTO order_items (order_id, product_id, quantity, unit_price, size, size_modifier_price,
                             temperature, ice_level, sugar_level, customizations_json, addons_total, subtotal)
    VALUES (p_order_id, p_product_id, p_quantity, v_price, p_size, v_size_price,
            p_temperature, p_ice_level, p_sugar_level, v_addons_json, v_addons_total,
            (v_price + v_size_price + v_addons_total) * p_quantity);
END;
$$;


-- sp_finalize_order: computes the order totals.
--   discount = manual discount, or the promo code's discount (promo wins), never more than the subtotal
--   tax      = (subtotal - discount) x tax rate from POS settings
--   total    = (subtotal - discount) + tax
--   change   = cash received - total (cash only)
CREATE OR REPLACE PROCEDURE sp_finalize_order(
    p_order_id        int,
    p_discount_type   varchar,
    p_discount_value  numeric,
    p_promo_code      varchar,
    p_amount_tendered numeric,
    p_reference_code  varchar)
LANGUAGE plpgsql AS $$
DECLARE
    v_mode     varchar;
    v_subtotal numeric;
    v_discount numeric := 0;
    v_tax_rate numeric;
    v_tax      numeric;
    v_total    numeric;
    v_promo    record;
BEGIN
    SELECT payment_mode INTO v_mode FROM orders WHERE id = p_order_id;
    SELECT COALESCE(SUM(subtotal), 0) INTO v_subtotal FROM order_items WHERE order_id = p_order_id;

    -- 1. Manual discount typed by the cashier
    IF p_discount_value > 0 THEN
        IF p_discount_type = 'percentage' THEN
            v_discount := v_subtotal * p_discount_value / 100;
        ELSIF p_discount_type = 'fixed' THEN
            v_discount := p_discount_value;
        END IF;
    END IF;

    -- 2. A valid promo code replaces the manual discount
    IF p_promo_code IS NOT NULL THEN
        SELECT * INTO v_promo FROM vw_active_promos WHERE lower(code) = lower(p_promo_code);
        IF FOUND THEN
            IF v_promo.discount_type = 'percentage' THEN
                v_discount := v_subtotal * v_promo.value / 100;
            ELSE
                v_discount := v_promo.value;
            END IF;
        END IF;
    END IF;

    v_discount := LEAST(v_discount, v_subtotal);

    -- 3. Tax rate from POS settings (stored as text, e.g. '12')
    SELECT value::numeric INTO v_tax_rate FROM pos_settings WHERE key = 'tax_rate';
    v_tax   := (v_subtotal - v_discount) * COALESCE(v_tax_rate, 0) / 100;
    v_total := (v_subtotal - v_discount) + v_tax;

    -- 4. Save the totals. E-Wallet orders without a reference number wait for online payment.
    UPDATE orders
    SET    subtotal          = v_subtotal,
           discount_type     = COALESCE(NULLIF(p_discount_type, ''),
                                        CASE WHEN p_promo_code IS NOT NULL THEN 'promo' END),
           discount_value    = COALESCE(p_discount_value, 0),
           promo_code        = p_promo_code,
           promo_discount    = v_discount,
           tax_amount        = v_tax,
           total_amount      = v_total,
           amount_tendered   = CASE WHEN v_mode = 'Cash' THEN COALESCE(p_amount_tendered, 0) ELSE v_total END,
           change_amount     = CASE WHEN v_mode = 'Cash' THEN GREATEST(COALESCE(p_amount_tendered, 0) - v_total, 0) ELSE 0 END,
           payment_reference = p_reference_code,
           payment_status    = CASE WHEN v_mode = 'E-Wallet' AND p_reference_code IS NULL
                                    THEN 'Pending' ELSE 'Completed' END
    WHERE  id = p_order_id;
END;
$$;


-- sp_deduct_stock_for_order: deducts the ingredients of every product in the order from inventory.
-- needed = recipe quantity x number of cups. It reuses sp_stock_out (FIFO).
-- If an ingredient does not have enough stock it is skipped, so a sale is never blocked.
CREATE OR REPLACE PROCEDURE sp_deduct_stock_for_order(
    p_order_id int,
    p_user_id  int)
LANGUAGE plpgsql AS $$
DECLARE
    v_order_number varchar;
    r              record;
BEGIN
    SELECT order_number INTO v_order_number FROM orders WHERE id = p_order_id;

    FOR r IN SELECT pi.inventory_item_id,
                    i.quantity                              AS in_stock,
                    SUM(pi.quantity_required * oi.quantity) AS needed
             FROM   order_items oi
             JOIN   product_ingredients pi ON pi.product_id = oi.product_id
             JOIN   inventory_items i      ON i.id = pi.inventory_item_id
             WHERE  oi.order_id = p_order_id
             GROUP  BY pi.inventory_item_id, i.quantity
    LOOP
        IF r.in_stock >= r.needed THEN
            CALL sp_stock_out(r.inventory_item_id, r.needed::int,
                              'Auto-deducted for Order ' || v_order_number, p_user_id);
        END IF;
    END LOOP;
END;
$$;


-- sp_set_payment_reference: saves the Xendit invoice id of an E-Wallet order.
CREATE OR REPLACE PROCEDURE sp_set_payment_reference(
    p_order_id  int,
    p_reference varchar)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE orders SET payment_reference = p_reference WHERE id = p_order_id;
END;
$$;


-- sp_update_payment_status: called when Xendit reports a payment result.
--   PAID / SETTLED -> 'Completed',   EXPIRED -> 'Expired',   anything else is ignored.
CREATE OR REPLACE PROCEDURE sp_update_payment_status(
    p_order_number  varchar,
    p_xendit_status varchar)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE orders
    SET    payment_status = CASE WHEN p_xendit_status IN ('PAID', 'SETTLED') THEN 'Completed'
                                 ELSE 'Expired' END
    WHERE  order_number = p_order_number
      AND  p_xendit_status IN ('PAID', 'SETTLED', 'EXPIRED');
END;
$$;
