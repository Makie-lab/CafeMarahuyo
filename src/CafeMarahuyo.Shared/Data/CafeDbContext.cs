using CafeMarahuyo.Shared.Entities;
using CafeMarahuyo.Shared.Views;
using Microsoft.EntityFrameworkCore;

namespace CafeMarahuyo.Shared.Data
{
    public class CafeDbContext : DbContext
    {
        public CafeDbContext(DbContextOptions<CafeDbContext> options) : base(options)
        {
        }

        public DbSet<User> Users { get; set; } = null!;
        public DbSet<Category> Categories { get; set; } = null!;
        public DbSet<InventoryItem> InventoryItems { get; set; } = null!;
        public DbSet<InventoryBatch> InventoryBatches { get; set; } = null!;
        public DbSet<Transaction> Transactions { get; set; } = null!;

        // Read-only database VIEWS (created by Database/02_views.sql)
        public DbSet<VwInventoryItem> VwInventoryItems { get; set; } = null!;
        public DbSet<VwLowStockItem> VwLowStockItems { get; set; } = null!;
        public DbSet<VwTransactionHistory> VwTransactionHistory { get; set; } = null!;
        public DbSet<VwDailyStockMovement> VwDailyStockMovement { get; set; } = null!;
        public DbSet<VwDashboardSummary> VwDashboardSummary { get; set; } = null!;
        public DbSet<VwCategoryBreakdown> VwCategoryBreakdown { get; set; } = null!;
        public DbSet<VwUser> VwUsers { get; set; } = null!;
        
        protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
        {
            // Money and amounts are decimal(10,2): up to 99,999,999.99 with 2 decimal places.
            configurationBuilder.Properties<decimal>().HaveColumnType("decimal(10,2)");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            base.OnModelCreating(modelBuilder);

            // Views (no primary key, read-only)
            modelBuilder.Entity<VwInventoryItem>().HasNoKey().ToView("vw_inventory_items");
            modelBuilder.Entity<VwLowStockItem>().HasNoKey().ToView("vw_low_stock_items");
            modelBuilder.Entity<VwTransactionHistory>().HasNoKey().ToView("vw_transaction_history");
            modelBuilder.Entity<VwDailyStockMovement>().HasNoKey().ToView("vw_daily_stock_movement");
            modelBuilder.Entity<VwDashboardSummary>().HasNoKey().ToView("vw_dashboard_summary");
            modelBuilder.Entity<VwCategoryBreakdown>().HasNoKey().ToView("vw_category_breakdown");
            modelBuilder.Entity<VwUser>().HasNoKey().ToView("vw_users");

            // Indexes
            modelBuilder.Entity<User>().HasIndex(u => u.Username).IsUnique();
            modelBuilder.Entity<Category>().HasIndex(c => c.Name).IsUnique();
            
            modelBuilder.Entity<InventoryItem>().HasIndex(i => i.CategoryId);
            modelBuilder.Entity<InventoryItem>().HasIndex(i => i.Quantity);
            
            modelBuilder.Entity<InventoryBatch>().HasIndex(b => b.InventoryItemId);
            modelBuilder.Entity<InventoryBatch>().HasIndex(b => b.ExpirationDate);
            
            modelBuilder.Entity<Transaction>().HasIndex(t => t.ItemId);
            modelBuilder.Entity<Transaction>().HasIndex(t => t.CreatedAt);
            modelBuilder.Entity<Transaction>().HasIndex(t => t.Type);

            // Relationships
            modelBuilder.Entity<InventoryItem>()
                .HasOne(i => i.Category)
                .WithMany()
                .HasForeignKey(i => i.CategoryId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<InventoryBatch>()
                .HasOne(b => b.Item)
                .WithMany(i => i.Batches)
                .HasForeignKey(b => b.InventoryItemId)
                .OnDelete(DeleteBehavior.Cascade);

            // NO ACTION (not CASCADE): SQL Server allows only one cascade path into a table, and
            // transactions already gets one through inventory_batches (fk_transactions_batch ... ON DELETE SET NULL).
            // usp_delete_inventory_item deletes an item's logs itself before deleting the item.
            modelBuilder.Entity<Transaction>()
                .HasOne(t => t.Item)
                .WithMany()
                .HasForeignKey(t => t.ItemId)
                .OnDelete(DeleteBehavior.Restrict);

            modelBuilder.Entity<Transaction>()
                .HasOne(t => t.User)
                .WithMany()
                .HasForeignKey(t => t.PerformedBy)
                .OnDelete(DeleteBehavior.Restrict);

            var dateTimeConverter = new Microsoft.EntityFrameworkCore.Storage.ValueConversion.ValueConverter<System.DateTime, System.DateTime>(
                v => v.ToUniversalTime(),
                v => System.DateTime.SpecifyKind(v, System.DateTimeKind.Utc));

            var nullableDateTimeConverter = new Microsoft.EntityFrameworkCore.Storage.ValueConversion.ValueConverter<System.DateTime?, System.DateTime?>(
                v => v.HasValue ? v.Value.ToUniversalTime() : v,
                v => v.HasValue ? System.DateTime.SpecifyKind(v.Value, System.DateTimeKind.Utc) : v);

            foreach (var entityType in modelBuilder.Model.GetEntityTypes())
            {
                foreach (var property in entityType.GetProperties())
                {
                    if (property.ClrType == typeof(System.DateTime))
                    {
                        property.SetValueConverter(dateTimeConverter);
                    }
                    else if (property.ClrType == typeof(System.DateTime?))
                    {
                        property.SetValueConverter(nullableDateTimeConverter);
                    }
                }
            }
        }
    }
}
