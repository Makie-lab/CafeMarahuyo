/* =====================================================================
   Cafe Marahuyo Inventory System
   05_seed_demo.sql — demo categories, suppliers, items and 70 days of
   stock movements so the dashboard charts have data on first run.

   Runs only when SEED_DEMO_DATA=true and the Items table is empty.
   Every stock change goes through usp_Stock_In / usp_Stock_Out, so the
   demo data follows the same rules as real data (batches, FEFO, audit log).
   Random numbers are derived from CHECKSUM, so the data is repeatable.
   ===================================================================== */
USE [$(DB_NAME)];
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF EXISTS (SELECT 1 FROM dbo.Items)
BEGIN
    PRINT 'Demo data skipped: items already exist.';
    RETURN;
END

DECLARE @AdminId INT = (SELECT UserId FROM dbo.Users WHERE Username = N'admin');
DECLARE @ManagerId INT = ISNULL((SELECT UserId FROM dbo.Users WHERE Username = N'manager'), @AdminId);
DECLARE @StaffId INT = ISNULL((SELECT UserId FROM dbo.Users WHERE Username = N'staff'), @AdminId);
IF @AdminId IS NULL
BEGIN
    PRINT 'Demo data skipped: run 04_seed_users.sql first.';
    RETURN;
END

/* ---------- Categories & suppliers ---------- */
IF NOT EXISTS (SELECT 1 FROM dbo.Categories)
    INSERT dbo.Categories (Name, Description, Color)
    VALUES
        (N'Coffee Beans',         N'Whole bean and ground coffee',            '#7C4A2D'),
        (N'Milk & Dairy',         N'Fresh milk, cream and plant-based milk',  '#4A6A82'),
        (N'Syrups & Sauces',      N'Flavor syrups and sauces',                '#B8742A'),
        (N'Tea & Powders',        N'Matcha, tea and drink powders',           '#5E7A3A'),
        (N'Pastries & Food',      N'Baked goods and sandwiches',              '#A8433A'),
        (N'Packaging & Supplies', N'Cups, lids, straws, napkins and sugar',   '#6F6253');

IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers)
    INSERT dbo.Suppliers (Name, ContactPerson, Phone, Email, Address)
    VALUES
        (N'Benguet Highlands Coffee Co.', N'Ramon Dizon',      N'0917 555 0142', N'orders@benguethighlands.example', N'La Trinidad, Benguet'),
        (N'Laguna Fresh Dairy',           N'Grace Villanueva', N'0918 555 0187', N'sales@lagunafresh.example',       N'Calamba, Laguna'),
        (N'FlavorHouse Trading',          N'Mark Santos',      N'0927 555 0110', N'hello@flavorhouse.example',       N'Pasig City, Metro Manila'),
        (N'Panaderia Uno Bakeshop',       N'Liza Cruz',        N'0905 555 0133', N'orders@panaderiauno.example',     N'Quezon City, Metro Manila'),
        (N'PackRight Supplies PH',        N'Joel Mendoza',     N'0919 555 0164', N'support@packright.example',       N'Valenzuela City, Metro Manila');

/* ---------- Items and how the demo uses them ----------
   DailyUse      average units used per day
   ShelfLife     days until a delivered batch expires (NULL = no expiry)
   StopRestock   last N days without deliveries (creates low/out-of-stock alerts) */
DECLARE @Cfg TABLE
(
    Idx          INT IDENTITY(1, 1) PRIMARY KEY,
    Name         NVARCHAR(120),
    Category     NVARCHAR(60),
    Supplier     NVARCHAR(100),
    Unit         NVARCHAR(20),
    UnitCost     DECIMAL(12, 2),
    ReorderLevel INT,
    Opening      INT,
    DailyUse     DECIMAL(8, 2),
    ShelfLife    INT NULL,
    RestockQty   INT,
    StopRestock  INT,
    UseReason    NVARCHAR(30),
    Description  NVARCHAR(500),
    ItemId       INT NULL,
    SupplierId   INT NULL
);

INSERT @Cfg (Name, Category, Supplier, Unit, UnitCost, ReorderLevel, Opening, DailyUse, ShelfLife, RestockQty, StopRestock, UseReason, Description)
VALUES
    (N'Arabica Beans (House Blend)', N'Coffee Beans',         N'Benguet Highlands Coffee Co.', N'kg',      850.00,   6,   24,  2.20, 180,   20, 0,  N'used', N'Medium roast house blend for espresso drinks'),
    (N'Robusta Beans',               N'Coffee Beans',         N'Benguet Highlands Coffee Co.', N'kg',      620.00,   5,   18,  1.10, 180,   15, 0,  N'used', N'Strong robusta for blends and iced coffee'),
    (N'Decaf Beans',                 N'Coffee Beans',         N'Benguet Highlands Coffee Co.', N'kg',      950.00,   2,    6,  0.35, 180,    5, 0,  N'used', N'Swiss water process decaf'),
    (N'Matcha Powder',               N'Tea & Powders',        N'FlavorHouse Trading',          N'kg',     2200.00,   2,    5,  0.42, 365,    4, 12, N'used', N'Culinary grade matcha'),
    (N'Cocoa Powder',                N'Tea & Powders',        N'FlavorHouse Trading',          N'kg',      480.00,   2,    6,  0.40, 365,    5, 0,  N'used', N'Dutch-processed cocoa for mochas'),
    (N'Fresh Whole Milk',            N'Milk & Dairy',         N'Laguna Fresh Dairy',           N'liters',   85.00,  15,   40,  9.00,   7,   45, 0,  N'used', N'Full cream fresh milk'),
    (N'Oat Milk',                    N'Milk & Dairy',         N'Laguna Fresh Dairy',           N'liters',  180.00,   8,   20,  2.60,  60,   24, 0,  N'used', N'Barista edition oat milk'),
    (N'Heavy Cream',                 N'Milk & Dairy',         N'Laguna Fresh Dairy',           N'liters',  220.00,   4,   10,  1.20,  14,   10, 0,  N'used', N'For whipped cream and specialty drinks'),
    (N'Almond Milk',                 N'Milk & Dairy',         N'Laguna Fresh Dairy',           N'liters',  195.00,   4,   10,  1.40,  60,   12, 13, N'used', N'Unsweetened almond milk'),
    (N'Vanilla Syrup',               N'Syrups & Sauces',      N'FlavorHouse Trading',          N'bottles', 320.00,   4,   12,  0.70, 365,   12, 0,  N'used', N'750 ml bottle'),
    (N'Caramel Syrup',               N'Syrups & Sauces',      N'FlavorHouse Trading',          N'bottles', 320.00,   4,   12,  0.80, 365,   12, 0,  N'used', N'750 ml bottle'),
    (N'Hazelnut Syrup',              N'Syrups & Sauces',      N'FlavorHouse Trading',          N'bottles', 340.00,   3,    6,  0.40, 365,    8, 0,  N'used', N'750 ml bottle'),
    (N'Chocolate Sauce',             N'Syrups & Sauces',      N'FlavorHouse Trading',          N'bottles', 280.00,   3,    8,  0.60, 180,    8, 11, N'used', N'For mochas and frappes'),
    (N'Butter Croissant',            N'Pastries & Food',      N'Panaderia Uno Bakeshop',       N'pcs',      45.00,  10,   30, 16.00,   3,   40, 0,  N'sold', N'Baked fresh every morning'),
    (N'Banana Bread Slice',          N'Pastries & Food',      N'Panaderia Uno Bakeshop',       N'pcs',      65.00,   6,   12,  5.00,   5,   20, 0,  N'sold', N'Individually wrapped'),
    (N'Assorted Cookies',            N'Pastries & Food',      N'Panaderia Uno Bakeshop',       N'pcs',      35.00,  15,   40, 11.00,  14,   60, 0,  N'sold', N'Chocolate chip, oatmeal and red velvet'),
    (N'Ham & Cheese Sandwich',       N'Pastries & Food',      N'Panaderia Uno Bakeshop',       N'pcs',      85.00,   6,   12,  6.00,   2,   14, 0,  N'sold', N'Delivered daily, keep refrigerated'),
    (N'Paper Cups 12oz',             N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       5.50, 150,  600, 45.00, NULL, 500, 0,  N'used', N'Double-wall hot cups'),
    (N'Paper Cups 16oz',             N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       6.50, 150,  500, 35.00, NULL, 500, 0,  N'used', N'Double-wall hot cups'),
    (N'Cup Lids',                    N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       2.50, 200,  800, 75.00, NULL, 1000, 0, N'used', N'Fits 12oz and 16oz cups'),
    (N'Paper Straws',                N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       3.00, 200,  700, 64.00, NULL, 1000, 9, N'used', N'Individually wrapped'),
    (N'Napkins',                     N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       1.50, 300, 1000, 90.00, NULL, 1500, 0, N'used', N'Two-ply'),
    (N'Sugar Packets',               N'Packaging & Supplies', N'PackRight Supplies PH',        N'pcs',       2.00, 150,  500, 40.00,  540, 500, 0, N'used', N'5 g white and brown sugar sticks');

UPDATE c SET c.SupplierId = s.SupplierId
FROM @Cfg AS c
JOIN dbo.Suppliers AS s ON s.Name = c.Supplier;

/* ---------- Create items through the stored procedure ---------- */
DECLARE @Created TABLE (ItemId INT, Sku VARCHAR(40));
DECLARE @Idx INT = 1, @Count INT = (SELECT COUNT(*) FROM @Cfg);
DECLARE @Name NVARCHAR(120), @CategoryId INT, @SupplierId INT, @Unit NVARCHAR(20), @UnitCost DECIMAL(12, 2),
        @Reorder INT, @Description NVARCHAR(500);

WHILE @Idx <= @Count
BEGIN
    SELECT @Name = c.Name, @CategoryId = cat.CategoryId, @SupplierId = c.SupplierId, @Unit = c.Unit,
           @UnitCost = c.UnitCost, @Reorder = c.ReorderLevel, @Description = c.Description
    FROM @Cfg AS c
    JOIN dbo.Categories AS cat ON cat.Name = c.Category
    WHERE c.Idx = @Idx;

    INSERT @Created (ItemId, Sku)
    EXEC dbo.usp_Item_Create
        @Name = @Name, @CategoryId = @CategoryId, @SupplierId = @SupplierId, @Unit = @Unit,
        @UnitCost = @UnitCost, @ReorderLevel = @Reorder, @Description = @Description,
        @InitialQuantity = 0, @UserId = @AdminId;

    SET @Idx += 1;
END

UPDATE c SET c.ItemId = i.ItemId
FROM @Cfg AS c
JOIN dbo.Items AS i ON i.Name = c.Name;

/* ---------- Simulate 70 days of deliveries, usage and waste ---------- */
DECLARE @Now DATETIME2(0) = dbo.fn_Now();
DECLARE @Today DATE = CAST(@Now AS DATE);
DECLARE @Days INT = 70;
DECLARE @d INT = -@Days;
DECLARE @Day DATE, @DayStart DATETIME2(0), @At DATETIME2(0), @Exp DATE, @Ref NVARCHAR(50), @Cost DECIMAL(12, 2);
DECLARE @ItemId INT, @Opening INT, @DailyUse DECIMAL(8, 2), @Shelf INT, @Restock INT, @StopRestock INT,
        @UseReason NVARCHAR(30), @Qty INT, @Use INT, @Expired INT, @IsWeekend BIT;
DECLARE @r1 FLOAT, @r2 FLOAT, @r3 FLOAT;

WHILE @d <= 0
BEGIN
    SET @Day = DATEADD(DAY, @d, @Today);
    SET @DayStart = CAST(@Day AS DATETIME2(0));
    SET @IsWeekend = CASE WHEN (DATEPART(WEEKDAY, @Day) + @@DATEFIRST - 1) % 7 IN (0, 6) THEN 1 ELSE 0 END;
    SET @Idx = 1;

    WHILE @Idx <= @Count
    BEGIN
        SELECT @ItemId = ItemId, @SupplierId = SupplierId, @UnitCost = UnitCost, @Reorder = ReorderLevel,
               @Opening = Opening, @DailyUse = DailyUse, @Shelf = ShelfLife, @Restock = RestockQty,
               @StopRestock = StopRestock, @UseReason = UseReason
        FROM @Cfg WHERE Idx = @Idx;

        SET @r1 = (ABS(CHECKSUM(@ItemId, @d, 11)) % 1000) / 1000.0;
        SET @r2 = (ABS(CHECKSUM(@ItemId, @d, 23)) % 1000) / 1000.0;
        SET @r3 = (ABS(CHECKSUM(@ItemId, @d, 37)) % 1000) / 1000.0;

        /* 07:00 opening count on the first day */
        IF @d = -@Days
        BEGIN
            SET @At = DATEADD(MINUTE, 7 * 60 + @Idx, @DayStart);
            SET @Exp = CASE WHEN @Shelf IS NULL THEN NULL ELSE DATEADD(DAY, @Shelf, @Day) END;
            EXEC dbo.usp_Stock_In
                @ItemId = @ItemId, @Quantity = @Opening, @UnitCost = @UnitCost, @ExpirationDate = @Exp,
                @SupplierId = @SupplierId, @ReferenceNo = N'OPENING', @Notes = N'Opening count',
                @Reason = N'opening', @MovementDate = @At, @UserId = @ManagerId, @Silent = 1;
        END

        /* 07:30 write off expired stock (the last 2 days are left as dashboard alerts) */
        IF @d < -2
        BEGIN
            SELECT @Expired = ISNULL(SUM(QuantityRemaining), 0)
            FROM dbo.StockBatches
            WHERE ItemId = @ItemId AND QuantityRemaining > 0 AND ExpirationDate < @Day;

            IF @Expired > 0
            BEGIN
                SET @At = DATEADD(MINUTE, 7 * 60 + 30 + @Idx, @DayStart);
                EXEC dbo.usp_Stock_Out
                    @ItemId = @ItemId, @Quantity = @Expired, @Reason = N'expired',
                    @Notes = N'Past expiration date', @MovementDate = @At, @UserId = @StaffId, @Silent = 1;
            END
        END

        /* 08:00 delivery when stock is at or near the reorder level */
        SELECT @Qty = QuantityOnHand FROM dbo.Items WHERE ItemId = @ItemId;
        IF @d > -@Days AND @Qty <= @Reorder + CEILING(@DailyUse) AND (@StopRestock = 0 OR @d < -@StopRestock)
        BEGIN
            SET @At = CASE WHEN @d = 0 THEN DATEADD(SECOND, @Idx * 5 - 30 * 60, @Now)
                           ELSE DATEADD(MINUTE, 8 * 60 + @Idx * 4, @DayStart) END;
            SET @Exp = CASE WHEN @Shelf IS NULL THEN NULL ELSE DATEADD(DAY, @Shelf, CAST(@At AS DATE)) END;
            SET @Cost = CAST(@UnitCost * (0.97 + @r3 * 0.06) AS DECIMAL(12, 2));
            SET @Ref = CONCAT(N'DR-', FORMAT(@At, 'yyyyMMdd'), N'-', RIGHT(CONCAT('0', @Idx), 2));
            SET @Qty = @Restock + CAST(@Restock * 0.1 * @r1 AS INT);
            EXEC dbo.usp_Stock_In
                @ItemId = @ItemId, @Quantity = @Qty, @UnitCost = @Cost, @ExpirationDate = @Exp,
                @SupplierId = @SupplierId, @ReferenceNo = @Ref, @Reason = N'purchase',
                @MovementDate = @At, @UserId = @ManagerId, @Silent = 1;
        END

        /* 12:00 occasional spoilage of perishables */
        IF @Shelf IS NOT NULL AND @Shelf <= 14 AND @r3 < 0.05
        BEGIN
            SELECT @Qty = QuantityOnHand FROM dbo.Items WHERE ItemId = @ItemId;
            IF @Qty > 0
            BEGIN
                SET @At = CASE WHEN @d = 0 THEN DATEADD(SECOND, @Idx * 5 - 20 * 60, @Now)
                               ELSE DATEADD(MINUTE, 12 * 60 + @Idx, @DayStart) END;
                EXEC dbo.usp_Stock_Out
                    @ItemId = @ItemId, @Quantity = 1, @Reason = N'spoiled',
                    @Notes = N'Damaged packaging / spoiled', @MovementDate = @At, @UserId = @StaffId, @Silent = 1;
            END
        END

        /* 17:00 end-of-day usage count */
        SELECT @Qty = QuantityOnHand FROM dbo.Items WHERE ItemId = @ItemId;
        SET @Use = FLOOR(@DailyUse * (0.6 + @r1 * 0.8) * CASE WHEN @IsWeekend = 1 THEN 1.25 ELSE 1.0 END + @r2);
        IF @Use > @Qty SET @Use = @Qty;
        IF @Use > 0
        BEGIN
            SET @At = CASE WHEN @d = 0 THEN DATEADD(SECOND, @Idx * 5 - 10 * 60, @Now)
                           ELSE DATEADD(MINUTE, 17 * 60 + @Idx * 2, @DayStart) END;
            EXEC dbo.usp_Stock_Out
                @ItemId = @ItemId, @Quantity = @Use, @Reason = @UseReason,
                @Notes = N'End-of-day usage count', @MovementDate = @At, @UserId = @StaffId, @Silent = 1;
        END

        SET @Idx += 1;
    END

    SET @d += 1;
END

/* Make the demo items look like they were created before the first movement. */
UPDATE dbo.Items SET CreatedAt = DATEADD(DAY, -@Days - 1, @Now);

DECLARE @MovementCount INT = (SELECT COUNT(*) FROM dbo.StockMovements);
PRINT CONCAT('Demo data created: ', @Count, ' items, ', @MovementCount, ' stock movements.');
GO
