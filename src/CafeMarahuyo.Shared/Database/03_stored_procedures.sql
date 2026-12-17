-- =====================================================================
--  CAFE MARAHUYO  |  03_stored_procedures.sql   (Microsoft SQL Server, T-SQL)
--  A STORED PROCEDURE is a named block of SQL saved in the database.
--  The app runs it with EXEC and passes the values as parameters:
--      EXEC dbo.usp_stock_in @p_item_id = 5, @p_quantity = 10, @p_expiration_date = '2027-01-31',
--                            @p_notes = 'Delivery', @p_user_id = 1;
--
--  Rule of the system:  every INSERT, UPDATE and DELETE goes through a stored procedure.
--  Naming:  usp_ = user stored procedure
--                  (SQL Server keeps the sp_ prefix for its own system procedures),
--           @p_  = parameter,  @v_ = variable (used inside the procedure).
--  OUTPUT parameters send a value back to the app (for example the new id).
--
--  Every procedure starts with:
--      SET NOCOUNT ON;     do not send "1 row affected" messages to the app
--      SET XACT_ABORT ON;  if any statement fails, undo the whole transaction
--  Procedures that change more than one table wrap the changes in
--  BEGIN TRANSACTION ... COMMIT TRANSACTION, so they are saved all together or not at all.
--
--  THROW stops the procedure and sends a message to the app, which shows it on screen.
--  The error number tells the app which HTTP status to answer with:
--      50400 = invalid input (400)     50404 = not found (404)     50409 = duplicate (409)
--
--  Text comparisons ignore upper and lower case, because the database uses the default
--  case-insensitive collation (SQL_Latin1_General_CP1_CI_AS): 'arabica' = 'Arabica'.
--
--  Applied once by the EF Core migration "AddConstraintsViewsAndProcedures".
-- =====================================================================


-- ============================ USERS ===================================

-- usp_register_user: creates a user account.
-- The app hashes the password (BCrypt) first, so the database never sees the plain password.
CREATE OR ALTER PROCEDURE dbo.usp_register_user
    @p_username      nvarchar(100),
    @p_password_hash nvarchar(255),
    @p_display_name  nvarchar(100),
    @p_role          nvarchar(20),
    @p_user_id       int OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF EXISTS (SELECT 1 FROM users WHERE username = @p_username)
        THROW 50409, 'Username already exists', 1;

    INSERT INTO users (username, password_hash, display_name, role)
    VALUES (@p_username, @p_password_hash, @p_display_name, COALESCE(@p_role, 'staff'));

    SET @p_user_id = SCOPE_IDENTITY();   -- the id the database just created
END;
GO


-- usp_delete_user: deletes a user account with three safety checks.
CREATE OR ALTER PROCEDURE dbo.usp_delete_user
    @p_user_id         int,
    @p_current_user_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id = @p_user_id)
        THROW 50404, 'User not found', 1;

    IF @p_user_id = @p_current_user_id
        THROW 50400, 'Cannot delete your own account', 1;

    IF EXISTS (SELECT 1 FROM transactions WHERE performed_by = @p_user_id)
        THROW 50400,
              'Cannot delete this user because they already recorded inventory transactions', 1;

    DELETE FROM users WHERE id = @p_user_id;
END;
GO


-- ============================ INVENTORY ===============================

-- usp_add_inventory_item: creates an item, its first batch, and the "Initial stock entry" log.
CREATE OR ALTER PROCEDURE dbo.usp_add_inventory_item
    @p_name            nvarchar(255),
    @p_category_id     int,
    @p_quantity        int,
    @p_unit            nvarchar(20),
    @p_cost_per_unit   decimal(10,2),
    @p_min_stock_level int,
    @p_expiration_date date,
    @p_description     nvarchar(max),
    @p_user_id         int,
    @p_item_id         int OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_batch_id int = NULL;
    DECLARE @v_message  nvarchar(400);

    -- 1. The name must be unique
    IF EXISTS (SELECT 1 FROM inventory_items WHERE name = @p_name)
    BEGIN
        SET @v_message = CONCAT('An item with the name ''', @p_name, ''' already exists.');
        THROW 50409, @v_message, 1;
    END;

    BEGIN TRANSACTION;

    -- 2. Save the item (created_at and updated_at use their DEFAULT SYSUTCDATETIME())
    INSERT INTO inventory_items (name, category_id, quantity, unit, cost_per_unit,
                                 min_stock_level, description)
    VALUES (@p_name, @p_category_id, @p_quantity, @p_unit, @p_cost_per_unit,
            @p_min_stock_level, @p_description);
    SET @p_item_id = SCOPE_IDENTITY();

    -- 3. Save the first batch (only if there is stock)
    IF @p_quantity > 0
    BEGIN
        INSERT INTO inventory_batches (item_id, quantity, expiration_date)
        VALUES (@p_item_id, @p_quantity, @p_expiration_date);
        SET @v_batch_id = SCOPE_IDENTITY();
    END;

    -- 4. Log the starting stock
    INSERT INTO transactions (item_id, batch_id, type, quantity, previous_quantity, new_quantity,
                              notes, performed_by)
    VALUES (@p_item_id, @v_batch_id, 'stock_in', @p_quantity, 0, @p_quantity,
            'Initial stock entry', @p_user_id);

    COMMIT TRANSACTION;
END;
GO


-- usp_update_inventory_item: edits item details. A NULL parameter means "keep the current value".
-- (Quantity is not edited here; it only changes through usp_stock_in / usp_stock_out.)
CREATE OR ALTER PROCEDURE dbo.usp_update_inventory_item
    @p_item_id         int,
    @p_name            nvarchar(255),
    @p_category_id     int,
    @p_unit            nvarchar(20),
    @p_cost_per_unit   decimal(10,2),
    @p_min_stock_level int,
    @p_description     nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_message nvarchar(400);

    IF EXISTS (SELECT 1 FROM inventory_items WHERE name = @p_name AND id <> @p_item_id)
    BEGIN
        SET @v_message = CONCAT('An item with the name ''', @p_name, ''' already exists.');
        THROW 50409, @v_message, 1;
    END;

    UPDATE inventory_items
    SET    name            = COALESCE(@p_name, name),
           category_id     = COALESCE(@p_category_id, category_id),
           unit            = COALESCE(@p_unit, unit),
           cost_per_unit   = COALESCE(@p_cost_per_unit, cost_per_unit),
           min_stock_level = COALESCE(@p_min_stock_level, min_stock_level),
           description     = COALESCE(@p_description, description),
           updated_at      = SYSUTCDATETIME()
    WHERE  id = @p_item_id;

    IF @@ROWCOUNT = 0   -- @@ROWCOUNT = number of rows the last statement changed
        THROW 50404, 'Item not found', 1;
END;
GO


-- usp_delete_inventory_item: deletes an item and its stock logs.
-- Its batches are removed by the FOREIGN KEY ... ON DELETE CASCADE.
CREATE OR ALTER PROCEDURE dbo.usp_delete_inventory_item
    @p_item_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM inventory_items WHERE id = @p_item_id)
        THROW 50404, 'Item not found', 1;

    IF EXISTS (SELECT 1 FROM product_ingredients WHERE inventory_item_id = @p_item_id)
        THROW 50400, 'This item is used in a product recipe. Remove it from the recipe first.', 1;

    BEGIN TRANSACTION;

    -- 1. Delete the item's stock logs first (the foreign key transactions.item_id has no CASCADE)
    DELETE FROM transactions WHERE item_id = @p_item_id;

    -- 2. Delete the item; its batches are deleted by ON DELETE CASCADE
    DELETE FROM inventory_items WHERE id = @p_item_id;

    COMMIT TRANSACTION;
END;
GO


-- usp_stock_in: adds stock to an item.
-- Stock with the same expiration date goes into the same batch; otherwise a new batch is made.
CREATE OR ALTER PROCEDURE dbo.usp_stock_in
    @p_item_id         int,
    @p_quantity        int,
    @p_expiration_date date,
    @p_notes           nvarchar(max),
    @p_user_id         int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_old_qty  int;
    DECLARE @v_batch_id int;

    -- 1. Check the input
    IF @p_quantity IS NULL OR @p_quantity <= 0
        THROW 50400, 'Valid whole number quantity is required', 1;

    BEGIN TRANSACTION;

    -- 2. Read the current quantity. UPDLOCK locks the item row until COMMIT,
    --    so two users cannot change the same item at the same time.
    SELECT @v_old_qty = quantity
    FROM   inventory_items WITH (UPDLOCK, ROWLOCK)
    WHERE  id = @p_item_id;

    IF @v_old_qty IS NULL
        THROW 50404, 'Item not found', 1;

    -- 3. Find a batch with the same expiration date (two empty dates count as the same)
    SELECT TOP (1) @v_batch_id = id
    FROM   inventory_batches
    WHERE  item_id = @p_item_id
      AND  (CAST(expiration_date AS date) = @p_expiration_date
            OR (expiration_date IS NULL AND @p_expiration_date IS NULL));

    -- 4. Add to that batch, or create a new one
    IF @v_batch_id IS NULL
    BEGIN
        INSERT INTO inventory_batches (item_id, quantity, expiration_date)
        VALUES (@p_item_id, @p_quantity, @p_expiration_date);
        SET @v_batch_id = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        UPDATE inventory_batches
        SET    quantity = quantity + @p_quantity, updated_at = SYSUTCDATETIME()
        WHERE  id = @v_batch_id;
    END;

    -- 5. Update the item total and log the movement
    UPDATE inventory_items
    SET    quantity = @v_old_qty + @p_quantity, updated_at = SYSUTCDATETIME()
    WHERE  id = @p_item_id;

    INSERT INTO transactions (item_id, batch_id, type, quantity, previous_quantity, new_quantity,
                              notes, performed_by)
    VALUES (@p_item_id, @v_batch_id, 'stock_in', @p_quantity, @v_old_qty, @v_old_qty + @p_quantity,
            COALESCE(@p_notes, ''), @p_user_id);

    COMMIT TRANSACTION;
END;
GO


-- usp_stock_out: removes stock using FIFO (First In, First Out):
-- the batch that expires first is used first; batches without an expiration date are used last.
CREATE OR ALTER PROCEDURE dbo.usp_stock_out
    @p_item_id  int,
    @p_quantity int,
    @p_notes    nvarchar(max),
    @p_user_id  int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_old_qty   int;
    DECLARE @v_remaining int = @p_quantity;   -- how much we still need to take
    DECLARE @v_batch_id  int;                 -- the batch we take from
    DECLARE @v_batch_qty int;                 -- how much that batch has
    DECLARE @v_take      int;                 -- how much we take from it

    -- 1. Check the input
    IF @p_quantity IS NULL OR @p_quantity <= 0
        THROW 50400, 'Valid whole number quantity is required', 1;

    BEGIN TRANSACTION;

    -- 2. Read (and lock) the current quantity, then check the available stock
    SELECT @v_old_qty = quantity
    FROM   inventory_items WITH (UPDLOCK, ROWLOCK)
    WHERE  id = @p_item_id;

    IF @v_old_qty IS NULL
        THROW 50404, 'Item not found', 1;

    IF @p_quantity > @v_old_qty
        THROW 50400, 'Insufficient stock', 1;

    -- 3. Take from the batches, earliest expiration first (batches without a date go last)
    WHILE @v_remaining > 0
    BEGIN
        SELECT TOP (1) @v_batch_id = id, @v_batch_qty = quantity
        FROM   inventory_batches
        WHERE  item_id = @p_item_id AND quantity > 0
        ORDER  BY CASE WHEN expiration_date IS NULL THEN 1 ELSE 0 END, expiration_date, id;

        IF @@ROWCOUNT = 0 BREAK;   -- no batch left

        SET @v_take = CASE WHEN @v_batch_qty < @v_remaining THEN @v_batch_qty ELSE @v_remaining END;

        UPDATE inventory_batches
        SET    quantity = quantity - @v_take, updated_at = SYSUTCDATETIME()
        WHERE  id = @v_batch_id;

        SET @v_remaining = @v_remaining - @v_take;
    END;

    -- 4. Remove empty batches (their old logs stay; batch_id becomes NULL by ON DELETE SET NULL)
    DELETE FROM inventory_batches WHERE item_id = @p_item_id AND quantity = 0;

    -- 5. Update the item total and log the movement
    UPDATE inventory_items
    SET    quantity = @v_old_qty - @p_quantity, updated_at = SYSUTCDATETIME()
    WHERE  id = @p_item_id;

    INSERT INTO transactions (item_id, type, quantity, previous_quantity, new_quantity,
                              notes, performed_by)
    VALUES (@p_item_id, 'stock_out', @p_quantity, @v_old_qty, @v_old_qty - @p_quantity,
            COALESCE(@p_notes, 'FIFO Deduction'), @p_user_id);

    COMMIT TRANSACTION;
END;
GO


-- ============================ POS MENU ================================

-- usp_add_product: adds a menu product and writes an "Add" entry to the product archive.
CREATE OR ALTER PROCEDURE dbo.usp_add_product
    @p_name          nvarchar(255),
    @p_category_name nvarchar(100),
    @p_price         decimal(10,2),
    @p_image_url     nvarchar(500),
    @p_description   nvarchar(max),
    @p_performed_by  nvarchar(100),
    @p_product_id    int OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_message nvarchar(400);

    IF EXISTS (SELECT 1 FROM products WHERE name = @p_name)
    BEGIN
        SET @v_message = CONCAT('A product named ''', @p_name, ''' already exists');
        THROW 50409, @v_message, 1;
    END;

    BEGIN TRANSACTION;

    INSERT INTO products (name, category_name, price, image_url, description)
    VALUES (@p_name, @p_category_name, @p_price, @p_image_url, @p_description);
    SET @p_product_id = SCOPE_IDENTITY();

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Add', @p_name, @p_performed_by,
            CONCAT(N'Added to ', @p_category_name, N' at ₱', FORMAT(@p_price, '0.00')));

    COMMIT TRANSACTION;
END;
GO


-- usp_update_product: edits a menu product and writes an "Edit" entry to the product archive.
-- A NULL image URL keeps the current image.
CREATE OR ALTER PROCEDURE dbo.usp_update_product
    @p_product_id    int,
    @p_name          nvarchar(255),
    @p_category_name nvarchar(100),
    @p_price         decimal(10,2),
    @p_is_available  bit,
    @p_description   nvarchar(max),
    @p_image_url     nvarchar(500),
    @p_performed_by  nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_message nvarchar(400);

    IF EXISTS (SELECT 1 FROM products WHERE name = @p_name AND id <> @p_product_id)
    BEGIN
        SET @v_message = CONCAT('A product named ''', @p_name, ''' already exists');
        THROW 50409, @v_message, 1;
    END;

    BEGIN TRANSACTION;

    UPDATE products
    SET    name          = @p_name,
           category_name = @p_category_name,
           price         = @p_price,
           is_available  = @p_is_available,
           description   = @p_description,
           image_url     = COALESCE(@p_image_url, image_url),
           updated_at    = SYSUTCDATETIME()
    WHERE  id = @p_product_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Product not found', 1;

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Edit', @p_name, @p_performed_by, 'Details updated');

    COMMIT TRANSACTION;
END;
GO


-- usp_remove_product: hides a product from the POS (soft delete) and writes a "Remove" entry
-- to the product archive. The row is kept so that old orders still show the product name.
CREATE OR ALTER PROCEDURE dbo.usp_remove_product
    @p_product_id   int,
    @p_performed_by nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_name nvarchar(255);

    SELECT @v_name = name FROM products WHERE id = @p_product_id;

    IF @v_name IS NULL
        THROW 50404, 'Product not found', 1;

    BEGIN TRANSACTION;

    UPDATE products
    SET    is_available = 0, updated_at = SYSUTCDATETIME()
    WHERE  id = @p_product_id;

    INSERT INTO product_archives (action, product_name, performed_by, details)
    VALUES ('Remove', @v_name, @p_performed_by, 'Soft deleted from menu');

    COMMIT TRANSACTION;
END;
GO


-- usp_add_product_ingredient: adds an inventory item to a product's recipe.
CREATE OR ALTER PROCEDURE dbo.usp_add_product_ingredient
    @p_product_id        int,
    @p_inventory_item_id int,
    @p_quantity_required int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM products WHERE id = @p_product_id)
        THROW 50404, 'Product not found', 1;

    IF NOT EXISTS (SELECT 1 FROM inventory_items WHERE id = @p_inventory_item_id)
        THROW 50404, 'Inventory item not found', 1;

    IF EXISTS (SELECT 1 FROM product_ingredients
               WHERE product_id = @p_product_id AND inventory_item_id = @p_inventory_item_id)
        THROW 50409, 'Ingredient already added to this product', 1;

    INSERT INTO product_ingredients (product_id, inventory_item_id, quantity_required)
    VALUES (@p_product_id, @p_inventory_item_id, @p_quantity_required);
END;
GO


-- usp_remove_product_ingredient: removes one line from a product's recipe.
CREATE OR ALTER PROCEDURE dbo.usp_remove_product_ingredient
    @p_product_id    int,
    @p_ingredient_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DELETE FROM product_ingredients WHERE id = @p_ingredient_id AND product_id = @p_product_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Ingredient not found', 1;
END;
GO


-- usp_update_size_price: changes the extra price of a cup size (e.g. Large = +20).
CREATE OR ALTER PROCEDURE dbo.usp_update_size_price
    @p_size_id        int,
    @p_price_modifier decimal(10,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    UPDATE size_modifiers SET price_modifier = @p_price_modifier WHERE id = @p_size_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Size not found', 1;
END;
GO


-- usp_toggle_size_modifier: shows or hides a cup size in the POS.
CREATE OR ALTER PROCEDURE dbo.usp_toggle_size_modifier
    @p_size_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    UPDATE size_modifiers
    SET    is_active = CASE WHEN is_active = 1 THEN 0 ELSE 1 END
    WHERE  id = @p_size_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Size not found', 1;
END;
GO


-- usp_add_addon: adds an add-on (milk, syrup, espresso shot ...) at the end of its category.
CREATE OR ALTER PROCEDURE dbo.usp_add_addon
    @p_category nvarchar(50),
    @p_name     nvarchar(100),
    @p_price    decimal(10,2),
    @p_addon_id int OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_message nvarchar(400);

    IF EXISTS (SELECT 1 FROM add_ons WHERE category = @p_category AND name = @p_name)
    BEGIN
        SET @v_message = CONCAT('The add-on ''', @p_name, ''' already exists in ', @p_category);
        THROW 50409, @v_message, 1;
    END;

    INSERT INTO add_ons (category, name, price, sort_order)
    VALUES (@p_category, @p_name, @p_price,
            (SELECT COALESCE(MAX(sort_order), 0) + 1 FROM add_ons WHERE category = @p_category));

    SET @p_addon_id = SCOPE_IDENTITY();
END;
GO


-- usp_update_addon: edits an add-on's category, name and price.
CREATE OR ALTER PROCEDURE dbo.usp_update_addon
    @p_addon_id int,
    @p_category nvarchar(50),
    @p_name     nvarchar(100),
    @p_price    decimal(10,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_message nvarchar(400);

    IF EXISTS (SELECT 1 FROM add_ons
               WHERE category = @p_category AND name = @p_name AND id <> @p_addon_id)
    BEGIN
        SET @v_message = CONCAT('The add-on ''', @p_name, ''' already exists in ', @p_category);
        THROW 50409, @v_message, 1;
    END;

    UPDATE add_ons
    SET    category = @p_category, name = @p_name, price = @p_price
    WHERE  id = @p_addon_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Add-on not found', 1;
END;
GO


-- usp_toggle_addon: shows or hides an add-on in the POS.
CREATE OR ALTER PROCEDURE dbo.usp_toggle_addon
    @p_addon_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    UPDATE add_ons
    SET    is_active = CASE WHEN is_active = 1 THEN 0 ELSE 1 END
    WHERE  id = @p_addon_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Add-on not found', 1;
END;
GO


-- usp_delete_addon: deletes an add-on permanently.
-- (Old orders keep their own copy of the add-on name and price, so they are not affected.)
CREATE OR ALTER PROCEDURE dbo.usp_delete_addon
    @p_addon_id int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DELETE FROM add_ons WHERE id = @p_addon_id;

    IF @@ROWCOUNT = 0
        THROW 50404, 'Add-on not found', 1;
END;
GO


-- usp_update_pos_settings: saves the tax rate and the receipt footer.
-- "UPSERT": UPDATE the setting, or INSERT it if it does not exist yet
-- (pos_settings.[key] is UNIQUE). [key] is in brackets because KEY is a reserved word in T-SQL.
CREATE OR ALTER PROCEDURE dbo.usp_update_pos_settings
    @p_tax_rate       decimal(10,2),
    @p_receipt_footer nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_tax_text nvarchar(20) = CAST(@p_tax_rate AS nvarchar(20));
    DECLARE @v_footer   nvarchar(max) = COALESCE(@p_receipt_footer, '');

    IF @p_tax_rate < 0 OR @p_tax_rate > 100
        THROW 50400, 'Tax rate must be between 0 and 100', 1;

    BEGIN TRANSACTION;

    UPDATE pos_settings SET value = @v_tax_text WHERE [key] = 'tax_rate';
    IF @@ROWCOUNT = 0
        INSERT INTO pos_settings ([key], value) VALUES ('tax_rate', @v_tax_text);

    UPDATE pos_settings SET value = @v_footer WHERE [key] = 'receipt_footer';
    IF @@ROWCOUNT = 0
        INSERT INTO pos_settings ([key], value) VALUES ('receipt_footer', @v_footer);

    COMMIT TRANSACTION;
END;
GO


-- ============================ ORDERS (checkout) =======================
-- When the cashier clicks Checkout, the app runs these four procedures
-- inside ONE database transaction:
--   1. usp_create_order            -> creates the order header and its order number
--   2. usp_add_order_item          -> once for every item in the cart
--   3. usp_finalize_order          -> computes discount, tax, total and change
--   4. usp_deduct_stock_for_order  -> deducts the recipe ingredients from inventory
-- If any step fails, the whole checkout is cancelled (ROLLBACK).

-- usp_create_order: creates an empty order and returns its id and number (ORD-YYYYMMDD-0001).
CREATE OR ALTER PROCEDURE dbo.usp_create_order
    @p_order_type   nvarchar(20),
    @p_payment_mode nvarchar(50),
    @p_cashier_name nvarchar(100),
    @p_order_id     int          OUTPUT,
    @p_order_number nvarchar(20) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_prefix nvarchar(12)  = CONCAT('ORD-', FORMAT(SYSUTCDATETIME(), 'yyyyMMdd'));
    DECLARE @v_footer nvarchar(max) = (SELECT value FROM pos_settings
                                       WHERE  [key] = 'receipt_footer');
    DECLARE @v_count  int;

    -- Order number = today's date + (number of orders today + 1)
    SELECT @v_count = COUNT(*) FROM orders WHERE order_number LIKE @v_prefix + '-%';
    SET @p_order_number = CONCAT(@v_prefix, '-', FORMAT(@v_count + 1, '0000'));

    -- Amounts start at 0 (DEFAULT) and are filled in by usp_finalize_order
    INSERT INTO orders (order_number, order_type, payment_mode, cashier_name, receipt_footer)
    VALUES (@p_order_number, @p_order_type, @p_payment_mode, @p_cashier_name, @v_footer);

    SET @p_order_id = SCOPE_IDENTITY();
END;
GO


-- usp_add_order_item: adds one cart item to the order.
-- Prices are read from the database (not from the browser), so they cannot be tampered with.
-- @p_addon_ids is a comma-separated list of add-on ids, for example '7,2'.
CREATE OR ALTER PROCEDURE dbo.usp_add_order_item
    @p_order_id    int,
    @p_product_id  int,
    @p_quantity    int,
    @p_size        nvarchar(50),
    @p_temperature nvarchar(20),
    @p_ice_level   nvarchar(30),
    @p_sugar_level nvarchar(30),
    @p_addon_ids   nvarchar(max)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_price        decimal(10,2);
    DECLARE @v_size_price   decimal(10,2);
    DECLARE @v_addons_total decimal(10,2);
    DECLARE @v_addons_json  nvarchar(max);
    DECLARE @v_message      nvarchar(400);

    -- 1. The product must exist and be available
    SELECT @v_price = price FROM products WHERE id = @p_product_id AND is_available = 1;
    IF @v_price IS NULL
    BEGIN
        SET @v_message = CONCAT('Product ID ', @p_product_id, ' is unavailable.');
        THROW 50400, @v_message, 1;
    END;

    -- 2. Extra price of the chosen size (0 if no size)
    SELECT @v_size_price = price_modifier FROM size_modifiers WHERE size_name = @p_size;
    SET @v_size_price = COALESCE(@v_size_price, 0);

    -- 3. Total price of the chosen add-ons, plus a JSON copy of them for the receipt.
    --    STRING_SPLIT turns '7,2' into rows; TRY_CAST turns each one into a number.
    SELECT @v_addons_total = COALESCE(SUM(price), 0)
    FROM   add_ons
    WHERE  id IN (SELECT TRY_CAST(value AS int) FROM STRING_SPLIT(@p_addon_ids, ','));

    SET @v_addons_json = (SELECT   id AS addOnId, name, price
                          FROM     add_ons
                          WHERE    id IN (SELECT TRY_CAST(value AS int)
                                          FROM   STRING_SPLIT(@p_addon_ids, ','))
                          ORDER BY id
                          FOR JSON PATH);

    -- 4. Save the line: subtotal = (product price + size price + add-ons) x quantity
    INSERT INTO order_items (order_id, product_id, quantity, unit_price, size, size_modifier_price,
                             temperature, ice_level, sugar_level, customizations_json,
                             addons_total, subtotal)
    VALUES (@p_order_id, @p_product_id, @p_quantity, @v_price, @p_size, @v_size_price,
            @p_temperature, @p_ice_level, @p_sugar_level, @v_addons_json, @v_addons_total,
            (@v_price + @v_size_price + @v_addons_total) * @p_quantity);
END;
GO


-- usp_finalize_order: computes the order totals.
--   discount = manual discount, or the promo code's discount (promo wins),
--              never more than the subtotal
--   tax      = (subtotal - discount) x tax rate from POS settings
--   total    = (subtotal - discount) + tax
--   change   = cash received - total (cash only)
CREATE OR ALTER PROCEDURE dbo.usp_finalize_order
    @p_order_id        int,
    @p_discount_type   nvarchar(20),
    @p_discount_value  decimal(10,2),
    @p_promo_code      nvarchar(50),
    @p_amount_tendered decimal(10,2),
    @p_reference_code  nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_mode        nvarchar(50);
    DECLARE @v_subtotal    decimal(10,2);
    DECLARE @v_discount    decimal(10,2) = 0;
    DECLARE @v_promo_type  nvarchar(20);
    DECLARE @v_promo_value decimal(10,2);
    DECLARE @v_tax_rate    decimal(10,2);
    DECLARE @v_tax         decimal(10,2);
    DECLARE @v_total       decimal(10,2);

    SELECT @v_mode = payment_mode FROM orders WHERE id = @p_order_id;
    SELECT @v_subtotal = COALESCE(SUM(subtotal), 0) FROM order_items WHERE order_id = @p_order_id;

    -- 1. Manual discount typed by the cashier
    IF @p_discount_value > 0
    BEGIN
        IF @p_discount_type = 'percentage'
            SET @v_discount = @v_subtotal * @p_discount_value / 100;
        ELSE IF @p_discount_type = 'fixed'
            SET @v_discount = @p_discount_value;
    END;

    -- 2. A valid promo code replaces the manual discount
    IF @p_promo_code IS NOT NULL
    BEGIN
        SELECT @v_promo_type = discount_type, @v_promo_value = value
        FROM   vw_active_promos
        WHERE  code = @p_promo_code;

        IF @v_promo_type = 'percentage'
            SET @v_discount = @v_subtotal * @v_promo_value / 100;
        ELSE IF @v_promo_type = 'fixed'
            SET @v_discount = @v_promo_value;
    END;

    -- The discount can never be more than the subtotal
    IF @v_discount > @v_subtotal
        SET @v_discount = @v_subtotal;

    -- 3. Tax rate from POS settings (stored as text, e.g. '12.00')
    SELECT @v_tax_rate = TRY_CAST(value AS decimal(10,2))
    FROM   pos_settings
    WHERE  [key] = 'tax_rate';
    SET @v_tax   = (@v_subtotal - @v_discount) * COALESCE(@v_tax_rate, 0) / 100;
    SET @v_total = (@v_subtotal - @v_discount) + @v_tax;

    -- 4. Save the totals. E-Wallet orders without a reference number wait for online payment.
    UPDATE orders
    SET    subtotal          = @v_subtotal,
           discount_type     = COALESCE(NULLIF(@p_discount_type, ''),
                                        CASE WHEN @p_promo_code IS NOT NULL THEN 'promo' END),
           discount_value    = COALESCE(@p_discount_value, 0),
           promo_code        = @p_promo_code,
           promo_discount    = @v_discount,
           tax_amount        = @v_tax,
           total_amount      = @v_total,
           amount_tendered   = CASE WHEN @v_mode = 'Cash' THEN COALESCE(@p_amount_tendered, 0)
                                    ELSE @v_total END,
           change_amount     = CASE WHEN @v_mode = 'Cash'
                                     AND COALESCE(@p_amount_tendered, 0) > @v_total
                                    THEN @p_amount_tendered - @v_total ELSE 0 END,
           payment_reference = @p_reference_code,
           payment_status    = CASE WHEN @v_mode = 'E-Wallet' AND @p_reference_code IS NULL
                                    THEN 'Pending' ELSE 'Completed' END
    WHERE  id = @p_order_id;
END;
GO


-- usp_deduct_stock_for_order: deducts the ingredients of every product in the order from inventory.
-- needed = recipe quantity x number of cups. It reuses usp_stock_out (FIFO) for each ingredient.
-- If an ingredient does not have enough stock it is skipped, so a sale is never blocked.
-- A CURSOR reads the query result one row at a time.
CREATE OR ALTER PROCEDURE dbo.usp_deduct_stock_for_order
    @p_order_id int,
    @p_user_id  int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @v_notes    nvarchar(200);
    DECLARE @v_item_id  int;
    DECLARE @v_in_stock int;
    DECLARE @v_needed   int;

    SELECT @v_notes = CONCAT('Auto-deducted for Order ', order_number)
    FROM   orders
    WHERE  id = @p_order_id;

    DECLARE ingredient_cursor CURSOR LOCAL STATIC FOR
        SELECT   pi.inventory_item_id,
                 i.quantity                              AS in_stock,
                 SUM(pi.quantity_required * oi.quantity) AS needed
        FROM     order_items oi
        JOIN     product_ingredients pi ON pi.product_id = oi.product_id
        JOIN     inventory_items i      ON i.id = pi.inventory_item_id
        WHERE    oi.order_id = @p_order_id
        GROUP BY pi.inventory_item_id, i.quantity;

    OPEN ingredient_cursor;
    FETCH NEXT FROM ingredient_cursor INTO @v_item_id, @v_in_stock, @v_needed;

    WHILE @@FETCH_STATUS = 0   -- 0 = a row was read
    BEGIN
        IF @v_in_stock >= @v_needed
            EXEC dbo.usp_stock_out @p_item_id  = @v_item_id,
                                   @p_quantity = @v_needed,
                                   @p_notes    = @v_notes,
                                   @p_user_id  = @p_user_id;

        FETCH NEXT FROM ingredient_cursor INTO @v_item_id, @v_in_stock, @v_needed;
    END;

    CLOSE ingredient_cursor;
    DEALLOCATE ingredient_cursor;
END;
GO


-- usp_set_payment_reference: saves the Xendit invoice id of an E-Wallet order.
CREATE OR ALTER PROCEDURE dbo.usp_set_payment_reference
    @p_order_id  int,
    @p_reference nvarchar(100)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    UPDATE orders SET payment_reference = @p_reference WHERE id = @p_order_id;
END;
GO


-- usp_update_payment_status: called when Xendit reports a payment result.
--   PAID / SETTLED -> 'Completed',   EXPIRED -> 'Expired',   anything else is ignored.
CREATE OR ALTER PROCEDURE dbo.usp_update_payment_status
    @p_order_number  nvarchar(20),
    @p_xendit_status nvarchar(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    UPDATE orders
    SET    payment_status = CASE WHEN @p_xendit_status IN ('PAID', 'SETTLED') THEN 'Completed'
                                 ELSE 'Expired' END
    WHERE  order_number = @p_order_number
      AND  @p_xendit_status IN ('PAID', 'SETTLED', 'EXPIRED');
END;
GO
