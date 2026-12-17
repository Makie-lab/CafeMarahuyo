using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using CafeMarahuyo.Shared.Data;
using CafeMarahuyo.Shared.DTOs;
using CafeMarahuyo.Shared.Entities;
using CafeMarahuyo.Shared.Views;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using System.Security.Claims;

namespace CafeMarahuyo.Api.Controllers
{
    /// <summary>
    /// Inventory items and stock movement.
    /// Reads use the view vw_inventory_items; every change calls a stored procedure:
    /// usp_add_inventory_item, usp_update_inventory_item, usp_delete_inventory_item, usp_stock_in, usp_stock_out.
    /// </summary>
    [ApiController]
    [Route("api/inventory")]
    [Authorize]
    public class InventoryController : ControllerBase
    {
        private static readonly TimeZoneInfo PhTime = TimeZoneInfo.CreateCustomTimeZone("PH", TimeSpan.FromHours(8), "PH", "PH");
        private readonly CafeDbContext _context;

        public InventoryController(CafeDbContext context)
        {
            _context = context;
        }

        [HttpGet("categories")]
        public async Task<IActionResult> GetCategories()
        {
            var categories = await _context.Categories.OrderBy(c => c.Name).ToListAsync();
            return Ok(categories);
        }

        // VIEW: vw_inventory_items
        [HttpGet("export/excel")]
        public async Task<IActionResult> ExportExcel(
            [FromQuery] string? date_from, 
            [FromQuery] string? date_to)
        {
            var query = _context.VwInventoryItems.AsQueryable();
            var filename = "cafe_marahuyo_inventory";

            if (!string.IsNullOrEmpty(date_from) && DateTime.TryParse(date_from, out var dtFrom))
            {
                // Parse as local PH time, then to UTC
                dtFrom = TimeZoneInfo.ConvertTimeToUtc(dtFrom, PhTime);
                query = query.Where(i => i.UpdatedAt >= dtFrom);
                filename += $"_from_{date_from}";
            }

            if (!string.IsNullOrEmpty(date_to) && DateTime.TryParse(date_to, out var dtTo))
            {
                dtTo = TimeZoneInfo.ConvertTimeToUtc(dtTo.Date.AddDays(1).AddTicks(-1), PhTime);
                query = query.Where(i => i.UpdatedAt <= dtTo);
                filename += $"_to_{date_to}";
            }

            if (string.IsNullOrEmpty(date_from) && string.IsNullOrEmpty(date_to))
            {
                var timestamp = DateTime.UtcNow.AddHours(8).ToString("MM-dd-yyyy_hh-mm-tt");
                filename += $"_{timestamp}";
            }
            
            filename += ".xlsx";

            var items = await query.OrderBy(i => i.CategoryName).ThenBy(i => i.Name).ToListAsync();

            using var workbook = new ClosedXML.Excel.XLWorkbook();
            var ws = workbook.Worksheets.Add("Inventory");
            
            var headers = new[] { "ID", "Name", "Category", "Quantity", "Unit", "Cost Per Unit", "Min Stock Level", "Status", "Earliest Expiration Date", "Description", "Last Updated" };
            for (int i = 0; i < headers.Length; i++)
            {
                ws.Cell(1, i + 1).Value = headers[i];
                ws.Cell(1, i + 1).Style.Font.Bold = true;
                ws.Cell(1, i + 1).Style.Fill.BackgroundColor = ClosedXML.Excel.XLColor.LightGray;
            }

            int row = 2;
            foreach (var item in items)
            {
                ws.Cell(row, 1).Value = item.Id;
                ws.Cell(row, 2).Value = item.Name;
                ws.Cell(row, 3).Value = item.CategoryName;
                ws.Cell(row, 4).Value = item.Quantity;
                ws.Cell(row, 5).Value = item.Unit;
                ws.Cell(row, 6).Value = item.CostPerUnit;
                ws.Cell(row, 6).Style.NumberFormat.Format = "₱ #,##0.00";
                ws.Cell(row, 7).Value = item.MinStockLevel;
                ws.Cell(row, 8).Value = item.StockStatus;
                if (item.StockStatus == "Low Stock")
                {
                    ws.Cell(row, 8).Style.Font.FontColor = ClosedXML.Excel.XLColor.Red;
                }
                ws.Cell(row, 9).Value = item.EarliestExpiration?.ToString("yyyy-MM-dd") ?? "N/A";
                ws.Cell(row, 10).Value = item.Description;
                ws.Cell(row, 11).Value = item.UpdatedAt.AddHours(8).ToString("yyyy-MM-dd HH:mm:ss");
                row++;
            }

            ws.Columns().AdjustToContents();

            using var stream = new System.IO.MemoryStream();
            workbook.SaveAs(stream);

            Response.Headers.Append("Content-Disposition", $"attachment; filename={filename}");
            return File(stream.ToArray(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        }

        // VIEW: vw_inventory_items (search, filter, sort and page)
        [HttpGet]
        public async Task<IActionResult> GetInventory([FromQuery] string? search, [FromQuery] string? category, [FromQuery] string? status, [FromQuery] int page = 1, [FromQuery] int limit = 20, [FromQuery] string sort = "name", [FromQuery] string order = "asc")
        {
            var query = _context.VwInventoryItems.AsQueryable();

            if (!string.IsNullOrEmpty(search))
            {
                // LIKE '%search%'. SQL Server's default collation is case-insensitive, so "arabica" finds "Arabica".
                query = query.Where(i => i.Name.Contains(search) || (i.Description != null && i.Description.Contains(search)));
            }

            if (!string.IsNullOrEmpty(category) && category != "all" && int.TryParse(category, out int catId))
            {
                query = query.Where(i => i.CategoryId == catId);
            }

            if (status == "low")
            {
                query = query.Where(i => i.StockStatus == "Low Stock");
            }
            else if (status == "ok")
            {
                query = query.Where(i => i.StockStatus == "In Stock");
            }

            var total = await query.CountAsync();
            bool desc = order == "desc";

            query = sort.ToLower() switch
            {
                "quantity" => desc ? query.OrderByDescending(i => i.Quantity) : query.OrderBy(i => i.Quantity),
                "cost_per_unit" => desc ? query.OrderByDescending(i => i.CostPerUnit) : query.OrderBy(i => i.CostPerUnit),
                "updated_at" => desc ? query.OrderByDescending(i => i.UpdatedAt) : query.OrderBy(i => i.UpdatedAt),
                "category_name" => desc ? query.OrderByDescending(i => i.CategoryName) : query.OrderBy(i => i.CategoryName),
                // SQL Server sorts empty (NULL) dates first, so items that never expire are moved
                // to the end of an ascending list (soonest to expire first) and to the start of a descending one.
                "expiration_date" => desc
                    ? query.OrderByDescending(i => i.EarliestExpiration == null).ThenByDescending(i => i.EarliestExpiration)
                    : query.OrderBy(i => i.EarliestExpiration == null).ThenBy(i => i.EarliestExpiration),
                _ => desc ? query.OrderByDescending(i => i.Name) : query.OrderBy(i => i.Name)
            };

            var items = await query.Skip((page - 1) * limit).Take(limit).ToListAsync();
            var batches = await LoadBatchesAsync(items.Select(i => i.Id).ToList());

            return Ok(new InventoryListResponse
            {
                Items = items.Select(i => ToDto(i, batches)).ToList(),
                Pagination = new PaginationDto
                {
                    Page = page,
                    Limit = limit,
                    Total = total,
                    Pages = (int)Math.Ceiling(total / (double)limit)
                }
            });
        }

        // VIEW: vw_inventory_items
        [HttpGet("{id}")]
        public async Task<IActionResult> GetItem(int id)
        {
            var dto = await LoadItemDtoAsync(id);
            if (dto == null) return NotFound(new { error = "Item not found" });
            return Ok(dto);
        }

        // SP: usp_add_inventory_item (item + first batch + "Initial stock entry" log)
        [HttpPost]
        [Authorize(Roles = "admin,Inventory Manager")]
        public async Task<IActionResult> CreateItem([FromBody] CreateInventoryItemRequest req)
        {
            if (string.IsNullOrEmpty(req.Name) || req.CategoryId <= 0 || string.IsNullOrEmpty(req.Unit))
            {
                return BadRequest(new { error = "Name, category, unit, and cost are required" });
            }

            var result = await _context.CallAsync("usp_add_inventory_item",
                req.Name,
                req.CategoryId,
                req.Quantity,
                req.Unit,
                req.CostPerUnit,
                req.MinStockLevel > 0 ? req.MinStockLevel : 5,
                ParseDate(req.ExpirationDate),
                req.Description,
                CurrentUserId());

            var newId = (int)result["p_item_id"]!;
            return StatusCode(201, await LoadItemDtoAsync(newId));
        }

        // SP: usp_update_inventory_item (null = keep the current value)
        [HttpPut("{id}")]
        [Authorize(Roles = "admin,Inventory Manager")]
        public async Task<IActionResult> UpdateItem(int id, [FromBody] UpdateInventoryItemRequest req)
        {
            await _context.CallAsync("usp_update_inventory_item",
                id, req.Name, req.CategoryId, req.Unit, req.CostPerUnit, req.MinStockLevel, req.Description);

            return Ok(await LoadItemDtoAsync(id));
        }

        // SP: usp_delete_inventory_item (deletes the item's logs; its batches go by ON DELETE CASCADE)
        [HttpDelete("{id}")]
        [Authorize(Roles = "admin,Inventory Manager")]
        public async Task<IActionResult> DeleteItem(int id)
        {
            await _context.CallAsync("usp_delete_inventory_item", id);
            return Ok(new { message = "Item deleted successfully" });
        }

        // SP: usp_stock_in (adds to the batch with the same expiration date, or creates a new batch)
        [HttpPost("{id}/stock-in")]
        public async Task<IActionResult> StockIn(int id, [FromBody] StockAdjustmentRequest req)
        {
            await _context.CallAsync("usp_stock_in", id, req.Quantity, ParseDate(req.ExpirationDate), req.Notes, CurrentUserId());
            return Ok(await LoadItemDtoAsync(id));
        }

        // SP: usp_stock_out (FIFO: earliest expiration first)
        [HttpPost("{id}/stock-out")]
        public async Task<IActionResult> StockOut(int id, [FromBody] StockAdjustmentRequest req)
        {
            await _context.CallAsync("usp_stock_out", id, req.Quantity, req.Notes, CurrentUserId());
            return Ok(await LoadItemDtoAsync(id));
        }

        // ---------------- helpers ----------------

        private int CurrentUserId() => int.Parse(User.FindFirstValue("id")!);

        private static DateOnly? ParseDate(string? value) =>
            !string.IsNullOrEmpty(value) && DateTime.TryParse(value, out var date) ? DateOnly.FromDateTime(date) : null;

        private async Task<Dictionary<int, List<InventoryBatch>>> LoadBatchesAsync(List<int> itemIds)
        {
            var batches = await _context.InventoryBatches
                .Where(b => itemIds.Contains(b.InventoryItemId))
                .OrderBy(b => b.Id)
                .ToListAsync();
            return batches.GroupBy(b => b.InventoryItemId).ToDictionary(g => g.Key, g => g.ToList());
        }

        private async Task<InventoryItemDto?> LoadItemDtoAsync(int id)
        {
            var item = await _context.VwInventoryItems.FirstOrDefaultAsync(i => i.Id == id);
            if (item == null) return null;
            return ToDto(item, await LoadBatchesAsync(new List<int> { id }));
        }

        private static InventoryItemDto ToDto(VwInventoryItem i, Dictionary<int, List<InventoryBatch>> batches) => new()
        {
            Id = i.Id,
            Name = i.Name,
            CategoryId = i.CategoryId,
            Quantity = i.Quantity,
            Unit = i.Unit,
            CostPerUnit = i.CostPerUnit,
            MinStockLevel = i.MinStockLevel,
            ExpirationDate = i.EarliestExpiration?.ToString("yyyy-MM-dd"),
            Description = i.Description,
            CreatedAt = i.CreatedAt,
            UpdatedAt = i.UpdatedAt,
            CategoryName = i.CategoryName,
            CategoryIcon = i.CategoryIcon ?? "",
            Batches = (batches.TryGetValue(i.Id, out var list) ? list : new List<InventoryBatch>())
                .Select(b => new InventoryBatchDto
                {
                    Id = b.Id,
                    InventoryItemId = b.InventoryItemId,
                    Quantity = b.Quantity,
                    ExpirationDate = b.ExpirationDate?.ToString("yyyy-MM-dd")
                }).ToList()
        };
    }
}
