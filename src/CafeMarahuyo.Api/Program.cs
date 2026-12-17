using CafeMarahuyo.Shared.Auth;
using CafeMarahuyo.Shared.Data;
using Microsoft.AspNetCore.Builder;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using System;

var builder = WebApplication.CreateBuilder(args);

// Add services to the container.
// SqlServerExceptionFilter turns errors raised by stored procedures and constraints into { error: "..." } responses.
builder.Services.AddControllers(options => options.Filters.Add<CafeMarahuyo.Api.Filters.SqlServerExceptionFilter>());

// Add DbContexts. Both modules (inventory and POS) use the same local SQL Server database.
// The connection string is in appsettings.json (ConnectionStrings:DefaultConnection).
var connectionString = builder.Configuration.GetConnectionString("DefaultConnection")
    ?? throw new InvalidOperationException("ConnectionStrings:DefaultConnection is missing in appsettings.json.");

builder.Services.AddDbContext<CafeDbContext>(options =>
    options.UseSqlServer(connectionString));

builder.Services.AddDbContext<PosDbContext>(options =>
    options.UseSqlServer(connectionString));

// Add shared JWT Auth
builder.Services.AddSharedJwtAuthentication();

// Enable CORS if needed (for mobile/external apps in the future)
builder.Services.AddCors(options =>
{
    options.AddPolicy("AllowAll", builder =>
        builder.AllowAnyOrigin()
               .AllowAnyMethod()
               .AllowAnyHeader());
});

// Register Domain Services (OOP Pattern)
builder.Services.AddScoped<CafeMarahuyo.Api.Services.IInventoryManager, CafeMarahuyo.Api.Services.InventoryManager>();

var app = builder.Build();

// Ensure DB is created and seeded on startup
using (var scope = app.Services.CreateScope())
{
    var cafeContext = scope.ServiceProvider.GetRequiredService<CafeDbContext>();
    var posContext = scope.ServiceProvider.GetRequiredService<PosDbContext>();
    
    // Migrate and seed Data.
    // Order matters: the inventory context first, then the POS context, whose last migration
    // installs the constraints, views and stored procedures for both modules.
    DbInitializer.Initialize(cafeContext);
    PosDbInitializer.Initialize(posContext);
}

app.UseCors("AllowAll");

// Serve static files from wwwroot
app.UseDefaultFiles();
app.UseStaticFiles();

app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();

// Map fallback to index.html for SPA if necessary (but dashboard.html is separate)
// app.MapFallbackToFile("index.html");

// Locally hosted: open http://localhost:8080 on this computer.
// Other devices on the same Wi-Fi can use http://<this computer's IP>:8080. Set PORT to use another port.
var portStr = Environment.GetEnvironmentVariable("PORT") ?? "8080";
app.Run($"http://0.0.0.0:{portStr}");
