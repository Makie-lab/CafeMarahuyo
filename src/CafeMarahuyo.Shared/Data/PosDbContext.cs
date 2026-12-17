using System;
using Microsoft.EntityFrameworkCore;
using CafeMarahuyo.Shared.Entities;
using CafeMarahuyo.Shared.Views;

namespace CafeMarahuyo.Shared.Data
{
    public class PosDbContext : DbContext
    {
        public PosDbContext(DbContextOptions<PosDbContext> options) : base(options) { }

        public DbSet<Product> Products { get; set; } = null!;
        public DbSet<Promo> Promos { get; set; } = null!;
        public DbSet<Order> Orders { get; set; } = null!;
        public DbSet<OrderItem> OrderItems { get; set; } = null!;
        public DbSet<ProductArchive> ProductArchives { get; set; } = null!;
        
        // New entities
        public DbSet<SizeModifier> SizeModifiers { get; set; } = null!;
        public DbSet<AddOn> AddOns { get; set; } = null!;
        public DbSet<PosSettings> PosSettings { get; set; } = null!;
        public DbSet<ProductIngredient> ProductIngredients { get; set; } = null!;

        // Read-only database VIEWS (created by Database/02_views.sql)
        public DbSet<VwAvailableProduct> VwAvailableProducts { get; set; } = null!;
        public DbSet<VwActivePromo> VwActivePromos { get; set; } = null!;
        public DbSet<VwProductRecipe> VwProductRecipes { get; set; } = null!;
        public DbSet<VwOrderLine> VwOrderLines { get; set; } = null!;
        public DbSet<VwOrderSummary> VwOrderSummary { get; set; } = null!;
        public DbSet<VwDailySales> VwDailySales { get; set; } = null!;

        protected override void ConfigureConventions(ModelConfigurationBuilder configurationBuilder)
        {
            // Money and amounts are decimal(10,2): up to 99,999,999.99 with 2 decimal places.
            configurationBuilder.Properties<decimal>().HaveColumnType("decimal(10,2)");
        }

        protected override void OnModelCreating(ModelBuilder modelBuilder)
        {
            // Views (no primary key, read-only)
            modelBuilder.Entity<VwAvailableProduct>().HasNoKey().ToView("vw_available_products");
            modelBuilder.Entity<VwActivePromo>().HasNoKey().ToView("vw_active_promos");
            modelBuilder.Entity<VwProductRecipe>().HasNoKey().ToView("vw_product_recipes");
            modelBuilder.Entity<VwOrderLine>().HasNoKey().ToView("vw_order_lines");
            modelBuilder.Entity<VwOrderSummary>().HasNoKey().ToView("vw_order_summary");
            modelBuilder.Entity<VwDailySales>().HasNoKey().ToView("vw_daily_sales");

            // Dates are saved in UTC. SQL Server's datetime2 has no time zone, so mark them as UTC when they are read.
            var dateTimeConverter = new Microsoft.EntityFrameworkCore.Storage.ValueConversion.ValueConverter<DateTime, DateTime>(
                v => v.ToUniversalTime(),
                v => DateTime.SpecifyKind(v, DateTimeKind.Utc));

            var nullableDateTimeConverter = new Microsoft.EntityFrameworkCore.Storage.ValueConversion.ValueConverter<DateTime?, DateTime?>(
                v => v.HasValue ? v.Value.ToUniversalTime() : v,
                v => v.HasValue ? DateTime.SpecifyKind(v.Value, DateTimeKind.Utc) : v);

            foreach (var entityType in modelBuilder.Model.GetEntityTypes())
            {
                foreach (var property in entityType.GetProperties())
                {
                    if (property.ClrType == typeof(DateTime))
                    {
                        property.SetValueConverter(dateTimeConverter);
                    }
                    else if (property.ClrType == typeof(DateTime?))
                    {
                        property.SetValueConverter(nullableDateTimeConverter);
                    }
                }
            }

            // Products
            modelBuilder.Entity<Product>()
                .HasIndex(p => p.Name).IsUnique();

            // Product Ingredients
            modelBuilder.Entity<ProductIngredient>()
                .HasOne(pi => pi.Product)
                .WithMany(p => p.Ingredients)
                .HasForeignKey(pi => pi.ProductId)
                .OnDelete(DeleteBehavior.Cascade);

            // Promos
            modelBuilder.Entity<Promo>()
                .HasIndex(p => p.Code).IsUnique();

            // Orders
            modelBuilder.Entity<Order>()
                .HasIndex(o => o.OrderNumber).IsUnique();
            modelBuilder.Entity<Order>()
                .HasIndex(o => o.OrderDate);

            // Order Items
            modelBuilder.Entity<OrderItem>()
                .HasOne(oi => oi.Order)
                .WithMany(o => o.Items)
                .HasForeignKey(oi => oi.OrderId)
                .OnDelete(DeleteBehavior.Cascade);

            modelBuilder.Entity<OrderItem>()
                .HasOne(oi => oi.Product)
                .WithMany()
                .HasForeignKey(oi => oi.ProductId)
                .OnDelete(DeleteBehavior.Restrict);

            // PosSettings
            modelBuilder.Entity<PosSettings>()
                .HasIndex(s => s.Key).IsUnique();
        }
    }
}
