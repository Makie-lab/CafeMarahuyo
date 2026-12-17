-- =====================================================================
--  CAFE MARAHUYO  |  02_views.sql   (Microsoft SQL Server, T-SQL)
--  A VIEW is a saved SELECT query. The app reads it like a table:
--      SELECT * FROM vw_low_stock_items;
--  The app uses views for every list, report and dashboard card.
--
--  CREATE OR ALTER VIEW must be the only statement in its batch, so every view ends with GO.
--  Dates are saved in UTC, so "today" means the UTC day, the same clock the API uses.
--  Applied once by the EF Core migration "AddConstraintsViewsAndProcedures".
-- =====================================================================


-- ======================= INVENTORY MODULE =============================

-- 1. vw_inventory_items
--    Every inventory item with its category, total value, stock status
--    and the earliest expiration date of its batches.
--    Used by: Inventory page, item details, inventory Excel export.
CREATE OR ALTER VIEW dbo.vw_inventory_items AS
SELECT  i.id,
        i.name,
        i.category_id,
        c.name                       AS category_name,
        c.icon                       AS category_icon,
        i.quantity,
        i.unit,
        i.cost_per_unit,
        i.min_stock_level,
        i.quantity * i.cost_per_unit AS total_value,
        CASE WHEN i.quantity < i.min_stock_level THEN 'Low Stock'
             ELSE 'In Stock' END     AS stock_status,
        (SELECT MIN(b.expiration_date)
           FROM inventory_batches b
          WHERE b.item_id = i.id)    AS earliest_expiration,
        i.description,
        i.created_at,
        i.updated_at
FROM    inventory_items i
JOIN    categories c ON c.id = i.category_id;
GO


-- 2. vw_low_stock_items
--    Items whose quantity is below the minimum stock level.
--    stock_ratio = quantity / min_stock_level (lower = more urgent).
--    NULLIF(..., 0) avoids a division by zero.
--    Used by: Dashboard "Low Stock Alerts".
CREATE OR ALTER VIEW dbo.vw_low_stock_items AS
SELECT  v.*,
        ROUND(CAST(v.quantity AS decimal(10,2)) / NULLIF(v.min_stock_level, 0), 2) AS stock_ratio
FROM    vw_inventory_items v
WHERE   v.quantity < v.min_stock_level;
GO


-- 3. vw_transaction_history
--    Stock movement log with the item, category and the user who did it.
--    Used by: Transaction Logs page and its Excel export.
CREATE OR ALTER VIEW dbo.vw_transaction_history AS
SELECT  t.id,
        t.item_id,
        i.name          AS item_name,
        i.unit          AS item_unit,
        i.category_id,
        c.name          AS category_name,
        c.icon          AS category_icon,
        t.type,
        t.quantity,
        t.previous_quantity,
        t.new_quantity,
        t.expiration_date,
        t.notes,
        t.batch_id,
        t.performed_by,
        u.display_name  AS performed_by_name,
        t.created_at
FROM    transactions t
JOIN    inventory_items i ON i.id = t.item_id
JOIN    categories c      ON c.id = i.category_id
JOIN    users u           ON u.id = t.performed_by;
GO


-- 4. vw_daily_stock_movement
--    Total stock in / stock out per day.
--    Used by: Dashboard "7-Day Stock Activity" chart and vw_dashboard_summary.
CREATE OR ALTER VIEW dbo.vw_daily_stock_movement AS
SELECT  CAST(created_at AS date)                                    AS movement_date,
        SUM(CASE WHEN type = 'stock_in'  THEN quantity ELSE 0 END)  AS stock_in,
        SUM(CASE WHEN type = 'stock_out' THEN quantity ELSE 0 END)  AS stock_out,
        COUNT(*)                                                     AS transaction_count
FROM    transactions
GROUP BY CAST(created_at AS date);
GO


-- 5. vw_dashboard_summary
--    One row with the numbers shown on the dashboard cards.
--    Used by: Dashboard summary cards.
CREATE OR ALTER VIEW dbo.vw_dashboard_summary AS
SELECT
    (SELECT COUNT(*) FROM inventory_items)                           AS total_items,
    (SELECT COUNT(*) FROM vw_low_stock_items)                        AS low_stock_count,
    (SELECT COALESCE(SUM(total_value), 0) FROM vw_inventory_items)   AS total_value,
    COALESCE((SELECT stock_in FROM vw_daily_stock_movement
               WHERE movement_date = CAST(SYSUTCDATETIME() AS date)), 0)  AS today_stock_in,
    COALESCE((SELECT stock_out FROM vw_daily_stock_movement
               WHERE movement_date = CAST(SYSUTCDATETIME() AS date)), 0)  AS today_stock_out,
    COALESCE((SELECT transaction_count FROM vw_daily_stock_movement
               WHERE movement_date = CAST(SYSUTCDATETIME() AS date)), 0)  AS today_transactions;
GO


-- 6. vw_category_breakdown
--    Number of items and total stock value per category.
--    Used by: Dashboard "Category Distribution" chart.
CREATE OR ALTER VIEW dbo.vw_category_breakdown AS
SELECT  c.id                                           AS category_id,
        c.name                                         AS category_name,
        COALESCE(c.icon, 'inventory_2')                AS icon,
        COUNT(i.id)                                    AS item_count,
        COALESCE(SUM(i.quantity * i.cost_per_unit), 0) AS total_value
FROM    categories c
LEFT JOIN inventory_items i ON i.category_id = c.id
GROUP BY c.id, c.name, c.icon;
GO


-- 7. vw_users
--    User accounts WITHOUT the password hash (safe to show on screen).
--    Used by: User Management page.
CREATE OR ALTER VIEW dbo.vw_users AS
SELECT  id, username, display_name, role, created_at
FROM    users;
GO


-- ========================== POS MODULE ================================

-- 8. vw_available_products
--    Products that can be sold right now (bit column: 1 = true).
--    Used by: POS Terminal menu.
CREATE OR ALTER VIEW dbo.vw_available_products AS
SELECT  id, name, category_name, price, image_url, description, is_available
FROM    products
WHERE   is_available = 1;
GO


-- 9. vw_active_promos
--    Promo codes that are active and not yet expired.
--    Used by: promo code validation and usp_finalize_order.
CREATE OR ALTER VIEW dbo.vw_active_promos AS
SELECT  id, code, discount_type, value, valid_until
FROM    promos
WHERE   is_active = 1
  AND   (valid_until IS NULL OR valid_until >= SYSUTCDATETIME());
GO


-- 10. vw_product_recipes
--    Recipe lines: which inventory item (and how much) each product uses.
--    Joins the POS module (products) with the inventory module (inventory_items).
--    Used by: Recipe Management page.
CREATE OR ALTER VIEW dbo.vw_product_recipes AS
SELECT  pi.id                 AS ingredient_id,
        pi.product_id,
        p.name                AS product_name,
        pi.inventory_item_id,
        i.name                AS inventory_item_name,
        i.unit,
        pi.quantity_required
FROM    product_ingredients pi
JOIN    products p        ON p.id = pi.product_id
JOIN    inventory_items i ON i.id = pi.inventory_item_id;
GO


-- 11. vw_order_lines
--    Each item inside an order, with the product name.
--    Used by: receipts and Transaction History.
CREATE OR ALTER VIEW dbo.vw_order_lines AS
SELECT  oi.id,
        oi.order_id,
        oi.product_id,
        p.name AS product_name,
        oi.quantity,
        oi.unit_price,
        oi.size,
        oi.size_modifier_price,
        oi.temperature,
        oi.ice_level,
        oi.sugar_level,
        oi.customizations_json,
        oi.addons_total,
        oi.subtotal
FROM    order_items oi
JOIN    products p ON p.id = oi.product_id;
GO


-- 12. vw_order_summary
--    One row per order with its items as text, e.g. "2x Americano | 1x Matcha Latte".
--    The inner query groups the order lines per order; STRING_AGG joins their names.
--    Used by: Transaction History list, search and Excel export, receipts.
CREATE OR ALTER VIEW dbo.vw_order_summary AS
SELECT  o.id,
        o.order_number,
        o.order_date,
        o.order_type,
        o.payment_mode,
        o.payment_status,
        o.payment_reference,
        o.cashier_name,
        o.subtotal,
        o.discount_type,
        o.discount_value,
        o.promo_code,
        o.promo_discount,
        o.tax_amount,
        o.total_amount,
        o.amount_tendered,
        o.change_amount,
        o.receipt_footer,
        COALESCE(l.item_count, 0)  AS item_count,
        COALESCE(l.items_text, '') AS items_text
FROM    orders o
LEFT JOIN (SELECT  order_id,
                   COUNT(*) AS item_count,
                   STRING_AGG(CAST(CONCAT(quantity, 'x ', product_name) AS nvarchar(max)), ' | ')
                       WITHIN GROUP (ORDER BY id) AS items_text
           FROM    vw_order_lines
           GROUP BY order_id) l ON l.order_id = o.id;
GO


-- 13. vw_daily_sales
--    Number of orders and total revenue per day.
--    Used by: Transaction History "Today's Orders / Revenue" cards.
CREATE OR ALTER VIEW dbo.vw_daily_sales AS
SELECT  CAST(order_date AS date) AS sale_date,
        COUNT(*)                 AS total_orders,
        SUM(total_amount)        AS total_revenue
FROM    orders
GROUP BY CAST(order_date AS date);
GO
