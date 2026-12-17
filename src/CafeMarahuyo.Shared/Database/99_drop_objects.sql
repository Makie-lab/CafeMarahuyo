-- =====================================================================
--  CAFE MARAHUYO  |  99_drop_objects.sql   (Microsoft SQL Server, T-SQL)
--  Undo script used by the Down() step of migration "AddConstraintsViewsAndProcedures".
--  Removes the stored procedures, views and constraints added by files 01-03.
-- =====================================================================

-- Stored procedures
DROP PROCEDURE IF EXISTS
    dbo.usp_update_payment_status, dbo.usp_set_payment_reference, dbo.usp_deduct_stock_for_order,
    dbo.usp_finalize_order, dbo.usp_add_order_item, dbo.usp_create_order,
    dbo.usp_update_pos_settings, dbo.usp_delete_addon, dbo.usp_toggle_addon, dbo.usp_update_addon,
    dbo.usp_add_addon, dbo.usp_toggle_size_modifier, dbo.usp_update_size_price,
    dbo.usp_remove_product_ingredient, dbo.usp_add_product_ingredient, dbo.usp_remove_product,
    dbo.usp_update_product, dbo.usp_add_product, dbo.usp_stock_out, dbo.usp_stock_in,
    dbo.usp_delete_inventory_item, dbo.usp_update_inventory_item, dbo.usp_add_inventory_item,
    dbo.usp_delete_user, dbo.usp_register_user;

-- Views (dependent views first)
DROP VIEW IF EXISTS
    dbo.vw_daily_sales, dbo.vw_order_summary, dbo.vw_order_lines, dbo.vw_product_recipes,
    dbo.vw_active_promos, dbo.vw_available_products, dbo.vw_users, dbo.vw_category_breakdown,
    dbo.vw_dashboard_summary, dbo.vw_daily_stock_movement, dbo.vw_transaction_history,
    dbo.vw_low_stock_items, dbo.vw_inventory_items;

-- Indexes
DROP INDEX IF EXISTS ix_product_ingredients_inventory_item_id ON product_ingredients;
DROP INDEX IF EXISTS ix_transactions_batch_id ON transactions;

-- DEFAULT, CHECK, UNIQUE and FOREIGN KEY constraints
ALTER TABLE product_archives DROP CONSTRAINT IF EXISTS
    ck_product_archives_action, df_product_archives_timestamp;

ALTER TABLE order_items DROP CONSTRAINT IF EXISTS
    ck_order_items_amounts, ck_order_items_quantity,
    df_order_items_addons_total, df_order_items_size_modifier_price;

ALTER TABLE orders DROP CONSTRAINT IF EXISTS
    ck_orders_amounts, ck_orders_payment_status, ck_orders_payment_mode, ck_orders_order_type,
    df_orders_change_amount, df_orders_amount_tendered, df_orders_total_amount, df_orders_tax_amount,
    df_orders_promo_discount, df_orders_discount_value, df_orders_subtotal, df_orders_payment_status,
    df_orders_cashier_name, df_orders_order_type, df_orders_order_date;

ALTER TABLE promos DROP CONSTRAINT IF EXISTS
    ck_promos_value, ck_promos_discount_type, df_promos_created_at, df_promos_is_active;

ALTER TABLE add_ons DROP CONSTRAINT IF EXISTS
    ck_add_ons_price, uq_add_ons_category_name, df_add_ons_sort_order, df_add_ons_is_active;

ALTER TABLE size_modifiers DROP CONSTRAINT IF EXISTS
    ck_size_modifiers_price, uq_size_modifiers_size_name, df_size_modifiers_sort_order, df_size_modifiers_is_active;

ALTER TABLE product_ingredients DROP CONSTRAINT IF EXISTS
    ck_product_ingredients_quantity, uq_product_ingredients_product_item, fk_product_ingredients_inventory_item;

ALTER TABLE products DROP CONSTRAINT IF EXISTS
    ck_products_price, df_products_updated_at, df_products_created_at, df_products_is_available;

ALTER TABLE transactions DROP CONSTRAINT IF EXISTS
    ck_transactions_quantities, ck_transactions_type, fk_transactions_batch, df_transactions_created_at;

ALTER TABLE inventory_batches DROP CONSTRAINT IF EXISTS
    ck_inventory_batches_quantity, df_inventory_batches_updated_at, df_inventory_batches_created_at;

ALTER TABLE inventory_items DROP CONSTRAINT IF EXISTS
    ck_inventory_items_unit, ck_inventory_items_min_stock, ck_inventory_items_cost, ck_inventory_items_quantity,
    uq_inventory_items_name, df_inventory_items_updated_at, df_inventory_items_created_at,
    df_inventory_items_min_stock_level, df_inventory_items_cost_per_unit, df_inventory_items_quantity;

ALTER TABLE categories DROP CONSTRAINT IF EXISTS df_categories_icon;

ALTER TABLE users DROP CONSTRAINT IF EXISTS ck_users_role, df_users_created_at, df_users_role;
