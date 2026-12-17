using System;
using System.Linq;
using System.Threading.Tasks;
using CafeMarahuyo.Shared.Data;
using CafeMarahuyo.Shared.DTOs;
using CafeMarahuyo.Shared.Views;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace CafeMarahuyo.Api.Controllers
{
    /// <summary>
    /// Stock movement log (read-only). Both endpoints read the view vw_transaction_history,
    /// which joins transactions + inventory_items + categories + users.
    /// </summary>
    [ApiController]
    [Route("api/transactions")]
    [Authorize]
    public class TransactionsController : ControllerBase
    {
        private static readonly TimeZoneInfo PhTime = TimeZoneInfo.CreateCustomTimeZone("PH", TimeSpan.FromHours(8), "PH", "PH");
        private readonly CafeDbContext _context;

        public TransactionsController(CafeDbContext context)
        {
            _context = context;
        }

        // VIEW: vw_transaction_history
        [HttpGet]
        public async Task<IActionResult> GetTransactions(
            [FromQuery] string? item_id, 
            [FromQuery] string? category, 
            [FromQuery] string? type, 
            [FromQuery] string? date_from, 
            [FromQuery] string? date_to, 
            [FromQuery] int page = 1, 
            [FromQuery] int limit = 25)
        {
            var query = _context.VwTransactionHistory.AsQueryable();

            if (!string.IsNullOrEmpty(item_id) && int.TryParse(item_id, out int parsedItemId))
            {
                query = query.Where(t => t.ItemId == parsedItemId);
            }

            if (!string.IsNullOrEmpty(category) && category != "all" && int.TryParse(category, out int parsedCategoryId))
            {
                query = query.Where(t => t.CategoryId == parsedCategoryId);
            }

            if (!string.IsNullOrEmpty(type) && type != "all")
            {
                query = query.Where(t => t.Type == type);
            }

            if (!string.IsNullOrEmpty(date_from) && DateTime.TryParse(date_from, out var dtFrom))
            {
                dtFrom = dtFrom.ToUniversalTime();
                query = query.Where(t => t.CreatedAt >= dtFrom);
            }

            if (!string.IsNullOrEmpty(date_to) && DateTime.TryParse(date_to, out var dtTo))
            {
                dtTo = dtTo.Date.AddDays(1).AddTicks(-1).ToUniversalTime();
                query = query.Where(t => t.CreatedAt <= dtTo);
            }

            var total = await query.CountAsync();

            var transactions = await query
                .OrderByDescending(t => t.CreatedAt)
                .ThenByDescending(t => t.Id)
                .Skip((page - 1) * limit)
                .Take(limit)
                .ToListAsync();

            return Ok(new TransactionListResponse
            {
                Transactions = transactions.Select(ToDto).ToList(),
                Pagination = new PaginationDto
                {
                    Page = page,
                    Limit = limit,
                    Total = total,
                    Pages = (int)Math.Ceiling(total / (double)limit)
                }
            });
        }

        // VIEW: vw_transaction_history
        [HttpGet("export/excel")]
        public async Task<IActionResult> ExportExcel(
            [FromQuery] string? category, 
            [FromQuery] string? type, 
            [FromQuery] string? date_from, 
            [FromQuery] string? date_to)
        {
            var query = _context.VwTransactionHistory.AsQueryable();

            if (!string.IsNullOrEmpty(category) && category != "all" && int.TryParse(category, out int parsedCategoryId))
            {
                query = query.Where(t => t.CategoryId == parsedCategoryId);
            }
            if (!string.IsNullOrEmpty(type) && type != "all")
            {
                query = query.Where(t => t.Type == type);
            }
            var filename = "cafe_marahuyo_transactions";

            if (!string.IsNullOrEmpty(date_from) && DateTime.TryParse(date_from, out var dtFrom))
            {
                dtFrom = TimeZoneInfo.ConvertTimeToUtc(dtFrom, PhTime);
                query = query.Where(t => t.CreatedAt >= dtFrom);
                filename += $"_from_{date_from}";
            }
            if (!string.IsNullOrEmpty(date_to) && DateTime.TryParse(date_to, out var dtTo))
            {
                dtTo = TimeZoneInfo.ConvertTimeToUtc(dtTo.Date.AddDays(1).AddTicks(-1), PhTime);
                query = query.Where(t => t.CreatedAt <= dtTo);
                filename += $"_to_{date_to}";
            }

            if (string.IsNullOrEmpty(date_from) && string.IsNullOrEmpty(date_to))
            {
                var timestamp = DateTime.UtcNow.AddHours(8).ToString("MM-dd-yyyy_hh-mm-tt");
                filename += $"_{timestamp}";
            }
            
            filename += ".xlsx";

            var transactions = await query
                .OrderByDescending(t => t.CreatedAt)
                .ThenByDescending(t => t.Id)
                .ToListAsync();

            using var workbook = new ClosedXML.Excel.XLWorkbook();
            var ws = workbook.Worksheets.Add("Transactions");
            
            var headers = new[] { "ID", "Date", "Item", "Category", "Type", "Quantity", "Unit", "Previous Qty", "New Qty", "Notes", "Performed By" };
            for (int i = 0; i < headers.Length; i++)
            {
                ws.Cell(1, i + 1).Value = headers[i];
                ws.Cell(1, i + 1).Style.Font.Bold = true;
                ws.Cell(1, i + 1).Style.Fill.BackgroundColor = ClosedXML.Excel.XLColor.LightGray;
            }

            int row = 2;
            foreach (var t in transactions)
            {
                ws.Cell(row, 1).Value = t.Id;
                ws.Cell(row, 2).Value = t.CreatedAt.AddHours(8).ToString("yyyy-MM-dd HH:mm:ss");
                ws.Cell(row, 3).Value = t.ItemName;
                ws.Cell(row, 4).Value = t.CategoryName;
                ws.Cell(row, 5).Value = t.Type;
                
                if (t.Type == "stock_in")
                {
                    ws.Cell(row, 5).Style.Font.FontColor = ClosedXML.Excel.XLColor.Green;
                }
                else if (t.Type == "stock_out")
                {
                    ws.Cell(row, 5).Style.Font.FontColor = ClosedXML.Excel.XLColor.Red;
                }

                ws.Cell(row, 6).Value = t.Quantity;
                ws.Cell(row, 7).Value = t.ItemUnit;
                ws.Cell(row, 8).Value = t.PreviousQuantity;
                ws.Cell(row, 9).Value = t.NewQuantity;
                ws.Cell(row, 10).Value = t.Notes;
                ws.Cell(row, 11).Value = t.PerformedByName;

                row++;
            }

            ws.Columns().AdjustToContents();

            using var stream = new System.IO.MemoryStream();
            workbook.SaveAs(stream);

            Response.Headers.Append("Content-Disposition", $"attachment; filename={filename}");
            return File(stream.ToArray(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet");
        }

        private static TransactionDto ToDto(VwTransactionHistory t) => new()
        {
            Id = t.Id,
            ItemId = t.ItemId,
            Type = t.Type,
            Quantity = t.Quantity,
            PreviousQuantity = t.PreviousQuantity,
            NewQuantity = t.NewQuantity,
            ExpirationDate = t.ExpirationDate?.ToString("yyyy-MM-dd"),
            Notes = t.Notes,
            PerformedBy = t.PerformedBy,
            CreatedAt = t.CreatedAt,
            ItemName = t.ItemName,
            ItemUnit = t.ItemUnit,
            CategoryName = t.CategoryName,
            CategoryIcon = t.CategoryIcon ?? "",
            PerformedByName = t.PerformedByName
        };
    }
}
