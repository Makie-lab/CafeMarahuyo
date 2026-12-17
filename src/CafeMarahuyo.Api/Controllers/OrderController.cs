using System;
using System.Linq;
using System.Threading.Tasks;
using CafeMarahuyo.Shared.Data;
using CafeMarahuyo.Shared.DTOs;
using CafeMarahuyo.Shared.Views;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using System.Security.Claims;
using System.Collections.Generic;
using System.Text.Json;

namespace CafeMarahuyo.Api.Controllers
{
    /// <summary>
    /// POS terminal, order history and menu management.
    /// Reads use views (vw_available_products, vw_active_promos, vw_order_summary, vw_order_lines,
    /// vw_daily_sales, vw_product_recipes); every change calls a stored procedure (usp_...).
    /// </summary>
    [ApiController]
    [Route("api/orders")]
    [Authorize]
    public class OrderController : ControllerBase
    {
        private readonly PosDbContext _context;
        private readonly CafeMarahuyo.Api.Services.IInventoryManager _inventoryManager;
        private readonly IConfiguration _config;

        public OrderController(PosDbContext context, CafeMarahuyo.Api.Services.IInventoryManager inventoryManager, IConfiguration config)
        {
            _context = context;
            _inventoryManager = inventoryManager;
            _config = config;
        }

        private string CurrentDisplayName() => User.FindFirstValue("displayName") ?? "Unknown";

        // ==========================================
        // 1. PRODUCTS & CUSTOMIZATIONS
        // ==========================================

        // VIEW: vw_available_products
        [HttpGet("products")]
        public async Task<IActionResult> GetProducts()
        {
            var products = await _context.VwAvailableProducts
                .OrderBy(p => p.CategoryName)
                .ThenBy(p => p.Name)
                .Select(p => new ProductDto
                {
                    Id = p.Id,
                    Name = p.Name,
                    CategoryName = p.CategoryName,
                    Price = p.Price,
                    ImageUrl = p.ImageUrl,
                    Description = p.Description,
                    IsAvailable = p.IsAvailable
                })
                .ToListAsync();

            return Ok(products);
        }

        [HttpGet("size-modifiers")]
        public async Task<IActionResult> GetActiveSizeModifiers()
        {
            var sizes = await _context.SizeModifiers
                .Where(s => s.IsActive)
                .OrderBy(s => s.SortOrder)
                .Select(s => new SizeModifierDto
                {
                    Id = s.Id,
                    SizeName = s.SizeName,
                    PriceModifier = s.PriceModifier,
                    IsActive = s.IsActive,
                    SortOrder = s.SortOrder
                }).ToListAsync();
            return Ok(sizes);
        }

        [HttpGet("addons")]
        public async Task<IActionResult> GetActiveAddOns()
        {
            var addons = await _context.AddOns
                .Where(a => a.IsActive)
                .OrderBy(a => a.Category)
                .ThenBy(a => a.SortOrder)
                .Select(a => new AddOnDto
                {
                    Id = a.Id,
                    Category = a.Category,
                    Name = a.Name,
                    Price = a.Price,
                    IsActive = a.IsActive,
                    SortOrder = a.SortOrder
                }).ToListAsync();
            return Ok(addons);
        }

        [HttpGet("settings")]
        public async Task<IActionResult> GetSettings()
        {
            var settings = await _context.PosSettings.ToListAsync();
            
            var taxRateStr = settings.FirstOrDefault(s => s.Key == "tax_rate")?.Value ?? "0";
            var footer = settings.FirstOrDefault(s => s.Key == "receipt_footer")?.Value ?? "";

            decimal.TryParse(taxRateStr, System.Globalization.NumberStyles.Number, System.Globalization.CultureInfo.InvariantCulture, out decimal taxRate);

            return Ok(new PosSettingsDto { TaxRate = taxRate, ReceiptFooter = footer });
        }

        // VIEW: vw_active_promos (active and not expired)
        [HttpPost("validate-promo")]
        public async Task<IActionResult> ValidatePromo([FromBody] ValidatePromoRequest req)
        {
            var code = (req.PromoCode ?? "").ToLower();
            var promo = await _context.VwActivePromos.FirstOrDefaultAsync(p => p.Code.ToLower() == code);
            if (promo == null)
                return BadRequest(new { error = "Invalid or expired promo code" });

            return Ok(new { Code = promo.Code, DiscountType = promo.DiscountType, Value = promo.Value });
        }


        // ==========================================
        // 2. CHECKOUT & HISTORY
        // ==========================================

        // SPs: usp_create_order -> usp_add_order_item (per item) -> usp_finalize_order -> usp_deduct_stock_for_order
        [HttpPost("checkout")]
        public async Task<IActionResult> Checkout([FromBody] CreateOrderRequest req)
        {
            if (req.Items == null || !req.Items.Any())
                return BadRequest(new { error = "Order must contain at least one item." });

            int userId = int.TryParse(User.FindFirstValue("id"), out int parsedUserId) ? parsedUserId : 1;
            string? manualReference = string.IsNullOrWhiteSpace(req.ReferenceCode) ? null : req.ReferenceCode;
            bool useXendit = req.PaymentMode == "E-Wallet" && req.UseXendit;

            int orderId;
            string orderNumber;

            // All four stored procedures run in ONE database transaction.
            // If any of them THROWs an error, nothing is saved (the transaction is rolled back).
            await using (var transaction = await _context.Database.BeginTransactionAsync())
            {
                var created = await _context.CallAsync("usp_create_order", req.OrderType, req.PaymentMode, CurrentDisplayName());
                orderId = (int)created["p_order_id"]!;
                orderNumber = (string)created["p_order_number"]!;

                foreach (var item in req.Items)
                {
                    // Only the add-on ids are sent, as a comma-separated list such as "7,2".
                    // The procedure reads the prices from the add_ons table.
                    var addOnIds = string.Join(",", (item.AddOns ?? new List<CreateOrderItemAddOnRequest>()).Select(a => a.AddOnId));
                    await _context.CallAsync("usp_add_order_item", orderId, item.ProductId, item.Quantity,
                        item.Size, item.Temperature, item.IceLevel, item.SugarLevel, addOnIds);
                }

                await _context.CallAsync("usp_finalize_order", orderId, req.DiscountType, req.DiscountValue,
                    req.PromoCode, req.AmountTendered, useXendit ? null : manualReference);

                await _inventoryManager.DeductStockForOrderAsync(orderId, userId);

                await transaction.CommitAsync();
            }

            if (req.PaymentMode == "E-Wallet")
            {
                if (!useXendit)
                    return StatusCode(201, new { message = "Order created successfully with manual reference.", orderId, orderNumber });

                return await CreateXenditInvoiceAsync(orderId, orderNumber);
            }

            return StatusCode(201, new { message = "Order created successfully", orderId, orderNumber });
        }

        // The order is already saved (status 'Pending'). This only asks Xendit for a payment link.
        private async Task<IActionResult> CreateXenditInvoiceAsync(int orderId, string orderNumber)
        {
            var apiKey = _config["XenditApiKey"];
            if (string.IsNullOrEmpty(apiKey))
                return StatusCode(500, new { error = "Failed to generate E-Wallet payment link: Xendit API key not configured." });

            var totalAmount = await _context.Orders.Where(o => o.Id == orderId).Select(o => o.TotalAmount).FirstAsync();

            try
            {
                using var httpClient = new System.Net.Http.HttpClient();
                httpClient.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue(
                    "Basic", Convert.ToBase64String(System.Text.Encoding.ASCII.GetBytes($"{apiKey}:")));

                var payload = new
                {
                    external_id = orderNumber,
                    amount = (long)totalAmount,
                    payer_email = "customer@cafemarahuyo.com",
                    description = $"Cafe Marahuyo Order {orderNumber}"
                };

                var content = new System.Net.Http.StringContent(JsonSerializer.Serialize(payload), System.Text.Encoding.UTF8, "application/json");
                var response = await httpClient.PostAsync("https://api.xendit.co/v2/invoices", content);
                var responseString = await response.Content.ReadAsStringAsync();

                if (!response.IsSuccessStatusCode)
                    throw new Exception($"Xendit API returned {response.StatusCode}: {responseString}");

                var responseData = JsonSerializer.Deserialize<JsonElement>(responseString);
                var invoiceId = responseData.GetProperty("id").GetString();
                var invoiceUrl = responseData.GetProperty("invoice_url").GetString();

                await _context.CallAsync("usp_set_payment_reference", orderId, invoiceId);

                return StatusCode(201, new 
                { 
                    message = "Order created successfully. Please pay using the link.", 
                    orderId, 
                    orderNumber,
                    paymentUrl = invoiceUrl
                });
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { error = "Failed to generate E-Wallet payment link: " + ex.Message });
            }
        }

        // VIEWS: vw_order_summary + vw_order_lines
        [HttpGet("{id}/receipt")]
        public async Task<IActionResult> GetReceipt(int id)
        {
            var order = await _context.VwOrderSummary.FirstOrDefaultAsync(o => o.Id == id);
            if (order == null) return NotFound();

            var lines = await _context.VwOrderLines.Where(l => l.OrderId == id).OrderBy(l => l.Id).ToListAsync();
            return Ok(ToOrderDto(order, lines));
        }

        // VIEWS: vw_order_summary (search + filters) + vw_order_lines
        [HttpGet("history")]
        public async Task<IActionResult> GetHistory([FromQuery] string? search, [FromQuery] string? dateFrom, [FromQuery] string? dateTo, [FromQuery] string? paymentMode, [FromQuery] string? orderType)
        {
            var orders = await FilterOrders(search, dateFrom, dateTo, paymentMode, orderType)
                .OrderByDescending(o => o.OrderDate)
                .Take(100)
                .ToListAsync();

            var orderIds = orders.Select(o => o.Id).ToList();
            var lines = (await _context.VwOrderLines
                    .Where(l => orderIds.Contains(l.OrderId))
                    .OrderBy(l => l.Id)
                    .ToListAsync())
                .ToLookup(l => l.OrderId);

            return Ok(orders.Select(o => ToOrderDto(o, lines[o.Id])));
        }

        // VIEW: vw_order_summary (items_text is already "2x Americano | 1x Matcha Latte")
        [HttpGet("export/excel")]
        public async Task<IActionResult> ExportExcel([FromQuery] string? search, [FromQuery] string? dateFrom, [FromQuery] string? dateTo, [FromQuery] string? paymentMode, [FromQuery] string? orderType)
        {
            var filename = "cafe_marahuyo_pos_history";
            if (!string.IsNullOrEmpty(dateFrom) && DateTime.TryParse(dateFrom, out _)) filename += $"_from_{dateFrom}";
            if (!string.IsNullOrEmpty(dateTo) && DateTime.TryParse(dateTo, out _)) filename += $"_to_{dateTo}";
            if (string.IsNullOrEmpty(dateFrom) && string.IsNullOrEmpty(dateTo))
                filename += $"_{DateTime.UtcNow.AddHours(8):MM-dd-yyyy_hh-mm-tt}";
            filename += ".xlsx";

            var orders = await FilterOrders(search, dateFrom, dateTo, paymentMode, orderType)
                .OrderByDescending(o => o.OrderDate)
                .ToListAsync();

            using var workbook = new ClosedXML.Excel.XLWorkbook();
            var ws = workbook.Worksheets.Add("POS History");
            
            var headers = new[] { "Order #", "Date & Time", "Type", "Payment Mode", "Total Amount", "Cashier", "Items" };
            for (int i = 0; i < headers.Length; i++)
            {
                ws.Cell(1, i + 1).Value = headers[i];
                ws.Cell(1, i + 1).Style.Font.Bold = true;
                ws.Cell(1, i + 1).Style.Fill.BackgroundColor = ClosedXML.Excel.XLColor.LightGray;
            }

            int row = 2;
            foreach (var o in orders)
            {
                ws.Cell(row, 1).Value = o.OrderNumber;
                ws.Cell(row, 2).Value = o.OrderDate.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss");
                ws.Cell(row, 3).Value = o.OrderType;
                ws.Cell(row, 4).Value = o.PaymentMode;
                ws.Cell(row, 5).Value = o.TotalAmount;
                ws.Cell(row, 5).Style.NumberFormat.Format = "₱ #,##0.00";
                ws.Cell(row, 6).Value = o.CashierName;
                ws.Cell(row, 7).Value = o.ItemsText;
                row++;
            }

            ws.Columns().AdjustToContents();

            using var stream = new System.IO.MemoryStream();
            workbook.SaveAs(stream);

            Response.Headers.Append("Content-Disposition", $"attachment; filename={filename}");
            return File(stream.ToArray(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        }

        // VIEW: vw_daily_sales
        [HttpGet("history/summary")]
        public async Task<IActionResult> GetHistorySummary([FromQuery] string period = "daily") // daily, weekly, monthly
        {
            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var fromDate = period switch
            {
                "daily" => today,
                "weekly" => today.AddDays(-7),
                "monthly" => today.AddDays(-30),
                _ => DateOnly.MinValue
            };

            var days = _context.VwDailySales.Where(d => d.SaleDate >= fromDate);

            return Ok(new SalesSummaryDto
            {
                Period = period,
                TotalRevenue = await days.SumAsync(d => (decimal?)d.TotalRevenue) ?? 0,
                TotalOrders = await days.SumAsync(d => (int?)d.TotalOrders) ?? 0
            });
        }

        private IQueryable<VwOrderSummary> FilterOrders(string? search, string? dateFrom, string? dateTo, string? paymentMode, string? orderType)
        {
            var query = _context.VwOrderSummary.AsQueryable();

            if (!string.IsNullOrEmpty(search))
            {
                // LIKE '%search%' (case-insensitive with SQL Server's default collation)
                query = query.Where(o => o.OrderNumber.Contains(search) ||
                                         o.CashierName.Contains(search) ||
                                         o.ItemsText.Contains(search));
            }
            if (!string.IsNullOrEmpty(dateFrom) && DateTime.TryParse(dateFrom, out DateTime from))
            {
                var fromUtc = from.ToUniversalTime();
                query = query.Where(o => o.OrderDate >= fromUtc);
            }
            if (!string.IsNullOrEmpty(dateTo) && DateTime.TryParse(dateTo, out DateTime to))
            {
                var toUtc = to.ToUniversalTime().AddDays(1).AddTicks(-1);
                query = query.Where(o => o.OrderDate <= toUtc);
            }
            if (!string.IsNullOrEmpty(paymentMode))
            {
                query = query.Where(o => o.PaymentMode == paymentMode);
            }
            if (!string.IsNullOrEmpty(orderType))
            {
                query = query.Where(o => o.OrderType == orderType);
            }
            return query;
        }

        private static OrderDto ToOrderDto(VwOrderSummary o, IEnumerable<VwOrderLine> lines)
        {
            return new OrderDto
            {
                Id = o.Id,
                OrderNumber = o.OrderNumber,
                OrderDate = o.OrderDate.ToString("yyyy-MM-dd HH:mm:ss"),
                OrderType = o.OrderType,
                Subtotal = o.Subtotal,
                TaxAmount = o.TaxAmount,
                TotalAmount = o.TotalAmount,
                PaymentMode = o.PaymentMode,
                DiscountType = o.DiscountType,
                DiscountValue = o.DiscountValue,
                PromoCode = o.PromoCode,
                PromoDiscount = o.PromoDiscount,
                AmountTendered = o.AmountTendered,
                ChangeAmount = o.ChangeAmount,
                CashierName = o.CashierName,
                ReceiptFooter = o.ReceiptFooter,
                Items = lines.Select(i => new OrderItemDto
                {
                    ProductId = i.ProductId,
                    ProductName = i.ProductName,
                    Quantity = i.Quantity,
                    UnitPrice = i.UnitPrice,
                    Size = i.Size,
                    SizeModifierPrice = i.SizeModifierPrice,
                    Temperature = i.Temperature,
                    IceLevel = i.IceLevel,
                    SugarLevel = i.SugarLevel,
                    CustomizationsJson = i.CustomizationsJson,
                    AddonsTotal = i.AddonsTotal,
                    Subtotal = i.Subtotal
                }).ToList()
            };
        }

        // ==========================================
        // 3. SUPERADMIN PANEL (menu management)
        // ==========================================

        // TABLE products + VIEW vw_product_recipes
        [HttpGet("products/all")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> GetAllProductsAdmin()
        {
            var products = await _context.Products
                .OrderBy(p => p.CategoryName).ThenBy(p => p.Name)
                .ToListAsync();

            var recipes = (await _context.VwProductRecipes.OrderBy(r => r.IngredientId).ToListAsync())
                .ToLookup(r => r.ProductId);

            var result = products.Select(p => new ProductDto
            {
                Id = p.Id,
                Name = p.Name,
                CategoryName = p.CategoryName,
                Price = p.Price,
                ImageUrl = p.ImageUrl,
                Description = p.Description,
                IsAvailable = p.IsAvailable,
                Ingredients = recipes[p.Id].Select(r => new ProductIngredientDto
                {
                    Id = r.IngredientId,
                    ProductId = r.ProductId,
                    InventoryItemId = r.InventoryItemId,
                    InventoryItemName = r.InventoryItemName,
                    Unit = r.Unit,
                    QuantityRequired = r.QuantityRequired
                }).ToList()
            });

            return Ok(result);
        }

        // SP: usp_add_product_ingredient
        [HttpPost("products/{productId}/ingredients")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> AddProductIngredient(int productId, [FromBody] CreateProductIngredientRequest req)
        {
            await _context.CallAsync("usp_add_product_ingredient", productId, req.InventoryItemId, req.QuantityRequired);
            return Ok(new { message = "Ingredient added to recipe" });
        }

        // SP: usp_remove_product_ingredient
        [HttpDelete("products/{productId}/ingredients/{ingredientId}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> RemoveProductIngredient(int productId, int ingredientId)
        {
            await _context.CallAsync("usp_remove_product_ingredient", productId, ingredientId);
            return Ok(new { message = "Ingredient removed from recipe" });
        }

        // SP: usp_add_product (also writes the "Add" archive entry)
        [HttpPost("products")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> AddProduct([FromBody] CreateProductRequest req)
        {
            var result = await _context.CallAsync("usp_add_product",
                req.Name, req.CategoryName, req.Price, req.ImageUrl, req.Description, CurrentDisplayName());
            return Ok(new { message = "Product added successfully", id = (int)result["p_product_id"]! });
        }

        // SP: usp_update_product (also writes the "Edit" archive entry)
        [HttpPut("products/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> UpdateProduct(int id, [FromBody] UpdateProductRequest req)
        {
            await _context.CallAsync("usp_update_product",
                id, req.Name, req.CategoryName, req.Price, req.IsAvailable, req.Description, req.ImageUrl, CurrentDisplayName());
            return Ok(new { message = "Product updated" });
        }

        // SP: usp_remove_product (soft delete + "Remove" archive entry)
        [HttpDelete("products/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> RemoveProduct(int id)
        {
            await _context.CallAsync("usp_remove_product", id, CurrentDisplayName());
            return Ok(new { message = "Product removed" });
        }

        [HttpGet("size-modifiers/all")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> GetAllSizeModifiers()
        {
            return Ok(await _context.SizeModifiers.OrderBy(s => s.SortOrder).ToListAsync());
        }

        // SP: usp_update_size_price
        [HttpPut("size-modifiers/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> UpdateSizeModifier(int id, [FromBody] UpdateSizeModifierRequest req)
        {
            await _context.CallAsync("usp_update_size_price", id, req.PriceModifier);
            return Ok(new { message = "Size price updated" });
        }

        // SP: usp_toggle_size_modifier
        [HttpPatch("size-modifiers/{id}/toggle")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> ToggleSizeModifier(int id)
        {
            await _context.CallAsync("usp_toggle_size_modifier", id);
            return Ok(new { message = "Size visibility toggled" });
        }

        [HttpGet("addons/all")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> GetAllAddOns()
        {
            return Ok(await _context.AddOns.OrderBy(a => a.Category).ThenBy(a => a.SortOrder).ToListAsync());
        }

        // SP: usp_add_addon
        [HttpPost("addons")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> CreateAddOn([FromBody] CreateAddOnRequest req)
        {
            var result = await _context.CallAsync("usp_add_addon", req.Category, req.Name, req.Price);
            var newId = (int)result["p_addon_id"]!;
            return Ok(await _context.AddOns.FirstAsync(a => a.Id == newId));
        }

        // SP: usp_update_addon
        [HttpPut("addons/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> UpdateAddOn(int id, [FromBody] UpdateAddOnRequest req)
        {
            await _context.CallAsync("usp_update_addon", id, req.Category, req.Name, req.Price);
            return Ok(new { message = "Add-on updated" });
        }

        // SP: usp_toggle_addon
        [HttpPatch("addons/{id}/toggle")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> ToggleAddOn(int id)
        {
            await _context.CallAsync("usp_toggle_addon", id);
            return Ok(new { message = "Add-on toggled" });
        }

        // SP: usp_delete_addon
        [HttpDelete("addons/{id}")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> DeleteAddOn(int id)
        {
            await _context.CallAsync("usp_delete_addon", id);
            return Ok(new { message = "Add-on deleted" });
        }

        // SP: usp_update_pos_settings (UPSERT of tax_rate and receipt_footer)
        [HttpPut("settings")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> UpdateSettings([FromBody] UpdatePosSettingsRequest req)
        {
            await _context.CallAsync("usp_update_pos_settings", req.TaxRate, req.ReceiptFooter);
            return Ok(new { message = "Settings updated" });
        }

        [HttpGet("products/archives")]
        [Authorize(Roles = "admin")]
        public async Task<IActionResult> GetProductArchives()
        {
            var logs = await _context.ProductArchives.OrderByDescending(l => l.Timestamp).Take(100).ToListAsync();
            return Ok(logs.Select(l => new ProductAuditLogDto
            {
                Id = l.Id,
                Action = l.Action,
                ProductName = l.ProductName,
                PerformedBy = l.PerformedBy,
                Timestamp = l.Timestamp.ToString("yyyy-MM-dd HH:mm:ss"),
                Details = l.Details
            }));
        }

        // ==========================================
        // 4. WEBHOOKS
        // ==========================================

        // SP: usp_update_payment_status
        [HttpPost("xendit-webhook")]
        [AllowAnonymous]
        public async Task<IActionResult> XenditWebhook([FromBody] JsonElement payload)
        {
            try
            {
                // Basic validation (In production, validate Xendit callback token)
                var externalId = payload.GetProperty("external_id").GetString();
                var status = payload.GetProperty("status").GetString();

                if (string.IsNullOrEmpty(externalId)) return BadRequest();

                await _context.CallAsync("usp_update_payment_status", externalId, status);
                return Ok();
            }
            catch (Exception ex)
            {
                return StatusCode(500, new { error = "Webhook processing failed", details = ex.Message });
            }
        }
    }
}
