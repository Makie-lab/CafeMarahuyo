-- =====================================================================
--  CAFE MARAHUYO  |  00_precheck_existing_data.sql
--  NOT run by the app. Run it by hand (for example in the Neon SQL editor)
--  BEFORE deploying the new version to a database that already has data.
--
--  Each query lists rows that would break a new rule in 01_constraints.sql.
--  Every query should return 0 rows. If one returns rows, fix those rows first,
--  otherwise the migration stops and the app will not start.
--  (Dangling batch links and orphan recipe lines are cleaned automatically.)
-- =====================================================================

SELECT 'ck_users_role' AS rule, id, role::text AS bad_value FROM users
WHERE role NOT IN ('admin', 'staff', 'Inventory Manager')
UNION ALL
SELECT 'uq_inventory_items_name', MIN(id), name FROM inventory_items GROUP BY name HAVING COUNT(*) > 1
UNION ALL
SELECT 'ck_inventory_items (quantity/cost/min stock)', id, name FROM inventory_items
WHERE quantity < 0 OR cost_per_unit < 0 OR min_stock_level < 0
UNION ALL
SELECT 'ck_inventory_items_unit', id, unit FROM inventory_items
WHERE unit NOT IN ('kg', 'g', 'liters', 'ml', 'pcs', 'packs', 'bottles', 'boxes')
UNION ALL
SELECT 'ck_inventory_batches_quantity', id, quantity::text FROM inventory_batches WHERE quantity < 0
UNION ALL
SELECT 'ck_transactions_type', id, type FROM transactions WHERE type NOT IN ('stock_in', 'stock_out')
UNION ALL
SELECT 'ck_transactions_quantities', id, quantity::text FROM transactions
WHERE quantity < 0 OR previous_quantity < 0 OR new_quantity < 0
UNION ALL
SELECT 'ck_products_price', id, name FROM products WHERE price < 0
UNION ALL
SELECT 'uq_product_ingredients_product_item', MIN(id), product_id || '/' || inventory_item_id
FROM product_ingredients GROUP BY product_id, inventory_item_id HAVING COUNT(*) > 1
UNION ALL
SELECT 'ck_product_ingredients_quantity', id, quantity_required::text FROM product_ingredients
WHERE quantity_required <= 0
UNION ALL
SELECT 'uq_size_modifiers_size_name', MIN(id), size_name FROM size_modifiers GROUP BY size_name HAVING COUNT(*) > 1
UNION ALL
SELECT 'ck_size_modifiers_price', id, price_modifier::text FROM size_modifiers WHERE price_modifier < 0
UNION ALL
SELECT 'uq_add_ons_category_name', MIN(id), category || '/' || name FROM add_ons
GROUP BY category, name HAVING COUNT(*) > 1
UNION ALL
SELECT 'ck_add_ons_price', id, name FROM add_ons WHERE price < 0
UNION ALL
SELECT 'ck_promos', id, code FROM promos
WHERE discount_type NOT IN ('percentage', 'fixed') OR value <= 0
   OR (discount_type = 'percentage' AND value > 100)
UNION ALL
SELECT 'ck_orders_order_type', id, order_type FROM orders WHERE order_type NOT IN ('Dine-in', 'Takeout')
UNION ALL
SELECT 'ck_orders_payment_mode', id, payment_mode FROM orders WHERE payment_mode NOT IN ('Cash', 'E-Wallet')
UNION ALL
SELECT 'ck_orders_payment_status', id, payment_status FROM orders
WHERE payment_status NOT IN ('Pending', 'Completed', 'Expired')
UNION ALL
SELECT 'ck_orders_amounts', id, order_number FROM orders
WHERE subtotal < 0 OR promo_discount < 0 OR tax_amount < 0
   OR total_amount < 0 OR amount_tendered < 0 OR change_amount < 0
UNION ALL
SELECT 'ck_order_items_quantity / amounts', id, order_id::text FROM order_items
WHERE quantity <= 0 OR unit_price < 0 OR size_modifier_price < 0 OR addons_total < 0 OR subtotal < 0
UNION ALL
SELECT 'ck_product_archives_action', id, action FROM product_archives
WHERE action NOT IN ('Add', 'Edit', 'Remove');
