using System;
using System.ComponentModel.DataAnnotations.Schema;

// Read-only classes for the database VIEWS in Database/02_views.sql.
// EF Core maps each class to its view with .ToView("vw_...").HasNoKey(), so the
// controllers can write  _context.VwInventoryItems.Where(...)  and EF runs  SELECT ... FROM vw_inventory_items.
namespace CafeMarahuyo.Shared.Views
{
    // ============================ INVENTORY MODULE ============================

    /// <summary>vw_inventory_items</summary>
    public class VwInventoryItem : InventoryItemViewColumns { }

    /// <summary>vw_low_stock_items (same columns as vw_inventory_items + stock_ratio)</summary>
    public class VwLowStockItem : InventoryItemViewColumns
    {
        [Column("stock_ratio")] public decimal StockRatio { get; set; }
    }

    /// <summary>Columns shared by vw_inventory_items and vw_low_stock_items.</summary>
    public abstract class InventoryItemViewColumns
    {
        [Column("id")] public int Id { get; set; }
        [Column("name")] public string Name { get; set; } = string.Empty;
        [Column("category_id")] public int CategoryId { get; set; }
        [Column("category_name")] public string CategoryName { get; set; } = string.Empty;
        [Column("category_icon")] public string? CategoryIcon { get; set; }
        [Column("quantity")] public int Quantity { get; set; }
        [Column("unit")] public string Unit { get; set; } = string.Empty;
        [Column("cost_per_unit")] public decimal CostPerUnit { get; set; }
        [Column("min_stock_level")] public int MinStockLevel { get; set; }
        [Column("total_value")] public decimal TotalValue { get; set; }
        [Column("stock_status")] public string StockStatus { get; set; } = string.Empty;
        [Column("earliest_expiration")] public DateTime? EarliestExpiration { get; set; }
        [Column("description")] public string? Description { get; set; }
        [Column("created_at")] public DateTime CreatedAt { get; set; }
        [Column("updated_at")] public DateTime UpdatedAt { get; set; }
    }

    public class VwTransactionHistory
    {
        [Column("id")] public int Id { get; set; }
        [Column("item_id")] public int ItemId { get; set; }
        [Column("item_name")] public string ItemName { get; set; } = string.Empty;
        [Column("item_unit")] public string ItemUnit { get; set; } = string.Empty;
        [Column("category_id")] public int CategoryId { get; set; }
        [Column("category_name")] public string CategoryName { get; set; } = string.Empty;
        [Column("category_icon")] public string? CategoryIcon { get; set; }
        [Column("type")] public string Type { get; set; } = string.Empty;
        [Column("quantity")] public int Quantity { get; set; }
        [Column("previous_quantity")] public int PreviousQuantity { get; set; }
        [Column("new_quantity")] public int NewQuantity { get; set; }
        [Column("expiration_date")] public DateTime? ExpirationDate { get; set; }
        [Column("notes")] public string? Notes { get; set; }
        [Column("batch_id")] public int? BatchId { get; set; }
        [Column("performed_by")] public int PerformedBy { get; set; }
        [Column("performed_by_name")] public string PerformedByName { get; set; } = string.Empty;
        [Column("created_at")] public DateTime CreatedAt { get; set; }
    }

    public class VwDailyStockMovement
    {
        [Column("movement_date")] public DateOnly MovementDate { get; set; }
        [Column("stock_in")] public long StockIn { get; set; }
        [Column("stock_out")] public long StockOut { get; set; }
        [Column("transaction_count")] public long TransactionCount { get; set; }
    }

    public class VwDashboardSummary
    {
        [Column("total_items")] public long TotalItems { get; set; }
        [Column("low_stock_count")] public long LowStockCount { get; set; }
        [Column("total_value")] public decimal TotalValue { get; set; }
        [Column("today_stock_in")] public long TodayStockIn { get; set; }
        [Column("today_stock_out")] public long TodayStockOut { get; set; }
        [Column("today_transactions")] public long TodayTransactions { get; set; }
    }

    public class VwCategoryBreakdown
    {
        [Column("category_id")] public int CategoryId { get; set; }
        [Column("category_name")] public string CategoryName { get; set; } = string.Empty;
        [Column("icon")] public string Icon { get; set; } = string.Empty;
        [Column("item_count")] public long ItemCount { get; set; }
        [Column("total_value")] public decimal TotalValue { get; set; }
    }

    public class VwUser
    {
        [Column("id")] public int Id { get; set; }
        [Column("username")] public string Username { get; set; } = string.Empty;
        [Column("display_name")] public string DisplayName { get; set; } = string.Empty;
        [Column("role")] public string Role { get; set; } = string.Empty;
        [Column("created_at")] public DateTime CreatedAt { get; set; }
    }

    // ============================== POS MODULE ===============================

    public class VwAvailableProduct
    {
        [Column("id")] public int Id { get; set; }
        [Column("name")] public string Name { get; set; } = string.Empty;
        [Column("category_name")] public string CategoryName { get; set; } = string.Empty;
        [Column("price")] public decimal Price { get; set; }
        [Column("image_url")] public string? ImageUrl { get; set; }
        [Column("description")] public string? Description { get; set; }
        [Column("is_available")] public bool IsAvailable { get; set; }
    }

    public class VwActivePromo
    {
        [Column("id")] public int Id { get; set; }
        [Column("code")] public string Code { get; set; } = string.Empty;
        [Column("discount_type")] public string DiscountType { get; set; } = string.Empty;
        [Column("value")] public decimal Value { get; set; }
        [Column("valid_until")] public DateTime? ValidUntil { get; set; }
    }

    public class VwProductRecipe
    {
        [Column("ingredient_id")] public int IngredientId { get; set; }
        [Column("product_id")] public int ProductId { get; set; }
        [Column("product_name")] public string ProductName { get; set; } = string.Empty;
        [Column("inventory_item_id")] public int InventoryItemId { get; set; }
        [Column("inventory_item_name")] public string InventoryItemName { get; set; } = string.Empty;
        [Column("unit")] public string Unit { get; set; } = string.Empty;
        [Column("quantity_required")] public int QuantityRequired { get; set; }
    }

    public class VwOrderLine
    {
        [Column("id")] public int Id { get; set; }
        [Column("order_id")] public int OrderId { get; set; }
        [Column("product_id")] public int ProductId { get; set; }
        [Column("product_name")] public string ProductName { get; set; } = string.Empty;
        [Column("quantity")] public int Quantity { get; set; }
        [Column("unit_price")] public decimal UnitPrice { get; set; }
        [Column("size")] public string? Size { get; set; }
        [Column("size_modifier_price")] public decimal SizeModifierPrice { get; set; }
        [Column("temperature")] public string? Temperature { get; set; }
        [Column("ice_level")] public string? IceLevel { get; set; }
        [Column("sugar_level")] public string? SugarLevel { get; set; }
        [Column("customizations_json")] public string? CustomizationsJson { get; set; }
        [Column("addons_total")] public decimal AddonsTotal { get; set; }
        [Column("subtotal")] public decimal Subtotal { get; set; }
    }

    public class VwOrderSummary
    {
        [Column("id")] public int Id { get; set; }
        [Column("order_number")] public string OrderNumber { get; set; } = string.Empty;
        [Column("order_date")] public DateTime OrderDate { get; set; }
        [Column("order_type")] public string OrderType { get; set; } = string.Empty;
        [Column("payment_mode")] public string PaymentMode { get; set; } = string.Empty;
        [Column("payment_status")] public string PaymentStatus { get; set; } = string.Empty;
        [Column("payment_reference")] public string? PaymentReference { get; set; }
        [Column("cashier_name")] public string CashierName { get; set; } = string.Empty;
        [Column("subtotal")] public decimal Subtotal { get; set; }
        [Column("discount_type")] public string? DiscountType { get; set; }
        [Column("discount_value")] public decimal DiscountValue { get; set; }
        [Column("promo_code")] public string? PromoCode { get; set; }
        [Column("promo_discount")] public decimal PromoDiscount { get; set; }
        [Column("tax_amount")] public decimal TaxAmount { get; set; }
        [Column("total_amount")] public decimal TotalAmount { get; set; }
        [Column("amount_tendered")] public decimal AmountTendered { get; set; }
        [Column("change_amount")] public decimal ChangeAmount { get; set; }
        [Column("receipt_footer")] public string? ReceiptFooter { get; set; }
        [Column("item_count")] public long ItemCount { get; set; }
        [Column("items_text")] public string ItemsText { get; set; } = string.Empty;
    }

    public class VwDailySales
    {
        [Column("sale_date")] public DateOnly SaleDate { get; set; }
        [Column("total_orders")] public long TotalOrders { get; set; }
        [Column("total_revenue")] public decimal TotalRevenue { get; set; }
    }
}
