using System;
using System.Linq;
using System.Threading.Tasks;
using CafeMarahuyo.Shared.Data;
using CafeMarahuyo.Shared.DTOs;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace CafeMarahuyo.Api.Controllers
{
    /// <summary>
    /// Inventory dashboard. Every card and chart reads one database view:
    /// vw_dashboard_summary, vw_low_stock_items, vw_daily_stock_movement, vw_category_breakdown.
    /// </summary>
    [ApiController]
    [Route("api/dashboard")]
    [Authorize]
    public class DashboardController : ControllerBase
    {
        private readonly CafeDbContext _context;

        public DashboardController(CafeDbContext context)
        {
            _context = context;
        }

        // VIEW: vw_dashboard_summary (one row)
        [HttpGet("summary")]
        public async Task<IActionResult> GetSummary()
        {
            var s = await _context.VwDashboardSummary.FirstAsync();

            return Ok(new DashboardSummaryResponse
            {
                TotalItems = (int)s.TotalItems,
                LowStockCount = (int)s.LowStockCount,
                TotalValue = s.TotalValue,
                TodayStockIn = (int)s.TodayStockIn,
                TodayStockOut = (int)s.TodayStockOut,
                TodayTransactions = (int)s.TodayTransactions
            });
        }

        // VIEW: vw_low_stock_items (most urgent first)
        [HttpGet("low-stock")]
        public async Task<IActionResult> GetLowStock()
        {
            var items = await _context.VwLowStockItems
                .OrderBy(i => i.StockRatio)
                .Select(i => new InventoryItemDto
                {
                    Id = i.Id,
                    Name = i.Name,
                    CategoryId = i.CategoryId,
                    Quantity = i.Quantity,
                    Unit = i.Unit,
                    CostPerUnit = i.CostPerUnit,
                    MinStockLevel = i.MinStockLevel,
                    ExpirationDate = i.EarliestExpiration.HasValue ? i.EarliestExpiration.Value.ToString("yyyy-MM-dd") : null,
                    Description = i.Description,
                    CreatedAt = i.CreatedAt,
                    UpdatedAt = i.UpdatedAt,
                    CategoryName = i.CategoryName,
                    CategoryIcon = i.CategoryIcon ?? ""
                })
                .ToListAsync();

            return Ok(items);
        }

        // VIEW: vw_daily_stock_movement (last 7 days; days without movement show 0)
        [HttpGet("usage-chart")]
        public async Task<IActionResult> GetUsageChart()
        {
            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var firstDay = today.AddDays(-6);

            var days = await _context.VwDailyStockMovement
                .Where(d => d.MovementDate >= firstDay && d.MovementDate <= today)
                .ToDictionaryAsync(d => d.MovementDate);

            var response = new UsageChartResponse();
            for (var date = firstDay; date <= today; date = date.AddDays(1))
            {
                response.Labels.Add(date.ToString("ddd"));
                response.StockInData.Add(days.TryGetValue(date, out var d) ? (int)d.StockIn : 0);
                response.StockOutData.Add(days.TryGetValue(date, out var o) ? (int)o.StockOut : 0);
            }

            return Ok(response);
        }

        // VIEW: vw_category_breakdown
        [HttpGet("category-breakdown")]
        public async Task<IActionResult> GetCategoryBreakdown()
        {
            var grouped = await _context.VwCategoryBreakdown
                .OrderByDescending(c => c.TotalValue)
                .ToListAsync();

            return Ok(new CategoryBreakdownResponse
            {
                Labels = grouped.Select(g => g.CategoryName).ToList(),
                Values = grouped.Select(g => g.TotalValue).ToList(),
                Counts = grouped.Select(g => (int)g.ItemCount).ToList(),
                Icons = grouped.Select(g => g.Icon).ToList()
            });
        }
    }
}
