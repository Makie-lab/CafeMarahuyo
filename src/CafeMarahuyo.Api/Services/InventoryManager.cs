using System.Threading.Tasks;
using CafeMarahuyo.Shared.Data;

namespace CafeMarahuyo.Api.Services
{
    public interface IInventoryManager
    {
        Task DeductStockForOrderAsync(int orderId, int performedByUserId);
    }

    /// <summary>
    /// Deducts recipe ingredients from inventory after a sale by calling the stored procedure
    /// usp_deduct_stock_for_order (which reuses usp_stock_out for FIFO deduction).
    /// It uses the POS DbContext on purpose: the same scoped context (and the same open
    /// database transaction) as the checkout, so the order and the stock deduction are saved together.
    /// </summary>
    public class InventoryManager : IInventoryManager
    {
        private readonly PosDbContext _context;

        public InventoryManager(PosDbContext context)
        {
            _context = context;
        }

        public async Task DeductStockForOrderAsync(int orderId, int performedByUserId)
        {
            await _context.CallAsync("usp_deduct_stock_for_order", orderId, performedByUserId);
        }
    }
}
