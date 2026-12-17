-- =====================================================================
--  CAFE MARAHUYO  |  99_drop_objects.sql
--  Undo script used by the Down() step of migration "AddConstraintsViewsAndProcedures".
--  Removes the stored procedures, views and constraints added by files 01-03.
-- =====================================================================

-- Stored procedures
DROP PROCEDURE IF EXISTS sp_update_payment_status(varchar, varchar);
DROP PROCEDURE IF EXISTS sp_set_payment_reference(int, varchar);
DROP PROCEDURE IF EXISTS sp_deduct_stock_for_order(int, int);
DROP PROCEDURE IF EXISTS sp_finalize_order(int, varchar, numeric, varchar, numeric, varchar);
DROP PROCEDURE IF EXISTS sp_add_order_item(int, int, int, varchar, varchar, varchar, varchar, int[]);
DROP PROCEDURE IF EXISTS sp_create_order(varchar, varchar, varchar, int, varchar);
DROP PROCEDURE IF EXISTS sp_update_pos_settings(numeric, text);
DROP PROCEDURE IF EXISTS sp_delete_addon(int);
DROP PROCEDURE IF EXISTS sp_toggle_addon(int);
DROP PROCEDURE IF EXISTS sp_update_addon(int, varchar, varchar, numeric);
DROP PROCEDURE IF EXISTS sp_add_addon(varchar, varchar, numeric, int);
DROP PROCEDURE IF EXISTS sp_toggle_size_modifier(int);
DROP PROCEDURE IF EXISTS sp_update_size_price(int, numeric);
DROP PROCEDURE IF EXISTS sp_remove_product_ingredient(int, int);
DROP PROCEDURE IF EXISTS sp_add_product_ingredient(int, int, int);
DROP PROCEDURE IF EXISTS sp_remove_product(int, varchar);
DROP PROCEDURE IF EXISTS sp_update_product(int, varchar, text, numeric, boolean, text, varchar, varchar);
DROP PROCEDURE IF EXISTS sp_add_product(varchar, text, numeric, varchar, text, varchar, int);
DROP PROCEDURE IF EXISTS sp_stock_out(int, int, text, int);
DROP PROCEDURE IF EXISTS sp_stock_in(int, int, date, text, int);
DROP PROCEDURE IF EXISTS sp_delete_inventory_item(int);
DROP PROCEDURE IF EXISTS sp_update_inventory_item(int, varchar, int, varchar, numeric, int, text);
DROP PROCEDURE IF EXISTS sp_add_inventory_item(varchar, int, int, varchar, numeric, int, date, text, int, int);
DROP PROCEDURE IF EXISTS sp_delete_user(int, int);
DROP PROCEDURE IF EXISTS sp_register_user(varchar, varchar, varchar, varchar, int);

-- Views (dependent views first)
DROP VIEW IF EXISTS vw_daily_sales;
DROP VIEW IF EXISTS vw_order_summary;
DROP VIEW IF EXISTS vw_order_lines;
DROP VIEW IF EXISTS vw_product_recipes;
DROP VIEW IF EXISTS vw_active_promos;
DROP VIEW IF EXISTS vw_available_products;
DROP VIEW IF EXISTS vw_users;
DROP VIEW IF EXISTS vw_category_breakdown;
DROP VIEW IF EXISTS vw_dashboard_summary;
DROP VIEW IF EXISTS vw_daily_stock_movement;
DROP VIEW IF EXISTS vw_transaction_history;
DROP VIEW IF EXISTS vw_low_stock_items;
DROP VIEW IF EXISTS vw_inventory_items;

-- Constraints and indexes
ALTER TABLE product_archives    DROP CONSTRAINT IF EXISTS ck_product_archives_action;
ALTER TABLE order_items         DROP CONSTRAINT IF EXISTS ck_order_items_amounts,
                                DROP CONSTRAINT IF EXISTS ck_order_items_quantity;
ALTER TABLE orders              DROP CONSTRAINT IF EXISTS ck_orders_amounts,
                                DROP CONSTRAINT IF EXISTS ck_orders_payment_status,
                                DROP CONSTRAINT IF EXISTS ck_orders_payment_mode,
                                DROP CONSTRAINT IF EXISTS ck_orders_order_type;
ALTER TABLE promos              DROP CONSTRAINT IF EXISTS ck_promos_value,
                                DROP CONSTRAINT IF EXISTS ck_promos_discount_type;
ALTER TABLE add_ons             DROP CONSTRAINT IF EXISTS ck_add_ons_price,
                                DROP CONSTRAINT IF EXISTS uq_add_ons_category_name;
ALTER TABLE size_modifiers      DROP CONSTRAINT IF EXISTS ck_size_modifiers_price,
                                DROP CONSTRAINT IF EXISTS uq_size_modifiers_size_name;
DROP INDEX IF EXISTS ix_product_ingredients_inventory_item_id;
ALTER TABLE product_ingredients DROP CONSTRAINT IF EXISTS ck_product_ingredients_quantity,
                                DROP CONSTRAINT IF EXISTS uq_product_ingredients_product_item,
                                DROP CONSTRAINT IF EXISTS fk_product_ingredients_inventory_item;
ALTER TABLE products            DROP CONSTRAINT IF EXISTS ck_products_price;
DROP INDEX IF EXISTS ix_transactions_batch_id;
ALTER TABLE transactions        DROP CONSTRAINT IF EXISTS ck_transactions_quantities,
                                DROP CONSTRAINT IF EXISTS ck_transactions_type,
                                DROP CONSTRAINT IF EXISTS fk_transactions_batch;
ALTER TABLE inventory_batches   DROP CONSTRAINT IF EXISTS ck_inventory_batches_quantity;
ALTER TABLE inventory_items     DROP CONSTRAINT IF EXISTS ck_inventory_items_unit,
                                DROP CONSTRAINT IF EXISTS ck_inventory_items_min_stock,
                                DROP CONSTRAINT IF EXISTS ck_inventory_items_cost,
                                DROP CONSTRAINT IF EXISTS ck_inventory_items_quantity,
                                DROP CONSTRAINT IF EXISTS uq_inventory_items_name;
ALTER TABLE users               DROP CONSTRAINT IF EXISTS ck_users_role;

-- Defaults
ALTER TABLE users             ALTER COLUMN role DROP DEFAULT, ALTER COLUMN created_at DROP DEFAULT;
ALTER TABLE categories        ALTER COLUMN icon DROP DEFAULT;
ALTER TABLE inventory_items   ALTER COLUMN quantity DROP DEFAULT, ALTER COLUMN cost_per_unit DROP DEFAULT,
                              ALTER COLUMN min_stock_level DROP DEFAULT, ALTER COLUMN created_at DROP DEFAULT,
                              ALTER COLUMN updated_at DROP DEFAULT;
ALTER TABLE inventory_batches ALTER COLUMN created_at DROP DEFAULT, ALTER COLUMN updated_at DROP DEFAULT;
ALTER TABLE transactions      ALTER COLUMN created_at DROP DEFAULT;
ALTER TABLE products          ALTER COLUMN is_available DROP DEFAULT, ALTER COLUMN created_at DROP DEFAULT,
                              ALTER COLUMN updated_at DROP DEFAULT;
ALTER TABLE size_modifiers    ALTER COLUMN is_active DROP DEFAULT, ALTER COLUMN sort_order DROP DEFAULT;
ALTER TABLE add_ons           ALTER COLUMN is_active DROP DEFAULT, ALTER COLUMN sort_order DROP DEFAULT;
ALTER TABLE promos            ALTER COLUMN is_active DROP DEFAULT, ALTER COLUMN created_at DROP DEFAULT;
ALTER TABLE orders            ALTER COLUMN order_date DROP DEFAULT, ALTER COLUMN order_type DROP DEFAULT,
                              ALTER COLUMN cashier_name DROP DEFAULT, ALTER COLUMN payment_status DROP DEFAULT,
                              ALTER COLUMN subtotal DROP DEFAULT, ALTER COLUMN discount_value DROP DEFAULT,
                              ALTER COLUMN promo_discount DROP DEFAULT, ALTER COLUMN tax_amount DROP DEFAULT,
                              ALTER COLUMN total_amount DROP DEFAULT, ALTER COLUMN amount_tendered DROP DEFAULT,
                              ALTER COLUMN change_amount DROP DEFAULT;
ALTER TABLE order_items       ALTER COLUMN size_modifier_price DROP DEFAULT, ALTER COLUMN addons_total DROP DEFAULT;
ALTER TABLE product_archives  ALTER COLUMN "timestamp" DROP DEFAULT;
