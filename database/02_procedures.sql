/* =====================================================================
   Cafe Marahuyo Inventory System
   02_procedures.sql — views, functions and stored procedures

   The PHP application talks to the database ONLY through the stored
   procedures in this file (its SQL login has EXECUTE permission and no
   table access). Business rules live here:
     * stock can only change through usp_Stock_In / usp_Stock_Out
     * stock outs consume batches First-Expired-First-Out (FEFO)
     * every change is written to dbo.StockMovements (audit trail)

   The procedures that list or report data read it through the 7 views
   below (vw_...). A procedure may read a view even though the app login
   has no SELECT permission, because the procedure and the view have the
   same owner (dbo); SQL Server calls this ownership chaining.

   Error numbers 50000-50999 carry user-facing messages; the PHP layer
   shows them as-is. Re-running this script is safe (CREATE OR ALTER).
   ===================================================================== */
USE [$(DB_NAME)];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   VIEWS & FUNCTIONS
   ===================================================================== */

/* Current stock position of every item, with value and expiry info.
   Stock value uses the cost of each remaining batch (FIFO valuation).
   Used by: usp_Item_List, usp_Item_Options, usp_Item_Get, usp_Dashboard_Summary,
   usp_Dashboard_Breakdown, usp_Dashboard_Attention, usp_Report_Inventory and vw_CategorySummary. */
CREATE OR ALTER VIEW dbo.vw_ItemStock
AS
SELECT
    i.ItemId,
    i.Sku,
    i.Name,
    i.CategoryId,
    c.Name          AS CategoryName,
    c.Color         AS CategoryColor,
    i.SupplierId,
    s.Name          AS SupplierName,
    i.Unit,
    i.UnitCost,
    i.ReorderLevel,
    i.QuantityOnHand,
    i.Description,
    i.IsArchived,
    i.CreatedAt,
    i.UpdatedAt,
    CAST(ISNULL(b.StockValue, 0) AS DECIMAL(16, 2)) AS StockValue,
    NULLIF(b.NextExpiry, '9999-12-31') AS NextExpiry,
    ISNULL(b.ExpiringQty, 0) AS ExpiringQty,
    ISNULL(b.ExpiredQty, 0)  AS ExpiredQty,
    CASE
        WHEN i.QuantityOnHand = 0 THEN 'out'
        WHEN i.QuantityOnHand <= i.ReorderLevel THEN 'low'
        ELSE 'ok'
    END AS StockStatus
FROM dbo.Items AS i
JOIN dbo.Categories AS c ON c.CategoryId = i.CategoryId
LEFT JOIN dbo.Suppliers AS s ON s.SupplierId = i.SupplierId
OUTER APPLY
(
    SELECT
        SUM(CAST(sb.QuantityRemaining AS DECIMAL(16, 2)) * sb.UnitCost) AS StockValue,
        MIN(ISNULL(sb.ExpirationDate, '9999-12-31')) AS NextExpiry,
        SUM(CASE WHEN sb.ExpirationDate >= t.Today AND sb.ExpirationDate <= DATEADD(DAY, 7, t.Today)
                 THEN sb.QuantityRemaining ELSE 0 END) AS ExpiringQty,
        SUM(CASE WHEN sb.ExpirationDate < t.Today THEN sb.QuantityRemaining ELSE 0 END) AS ExpiredQty
    FROM dbo.StockBatches AS sb
    CROSS JOIN (SELECT CAST(SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00') AS DATE) AS Today) AS t
    WHERE sb.ItemId = i.ItemId
      AND sb.QuantityRemaining > 0
) AS b;
GO

/* Consumption per item over the last @Days days (used + sold only;
   waste is excluded so it does not inflate reorder suggestions). */
CREATE OR ALTER FUNCTION dbo.fn_ItemUsage (@Days INT)
RETURNS TABLE
AS
RETURN
(
    SELECT
        m.ItemId,
        SUM(m.Quantity)  AS OutQty,
        SUM(m.TotalCost) AS OutValue,
        CAST(SUM(m.Quantity) AS DECIMAL(12, 2)) / NULLIF(@Days, 0) AS AvgDailyUsage
    FROM dbo.StockMovements AS m
    WHERE m.MovementType = 'OUT'
      AND m.Reason IN (N'used', N'sold')
      AND m.MovementDate >= DATEADD(DAY, -@Days, CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))
    GROUP BY m.ItemId
);
GO

/* User accounts WITHOUT the password hash, with the lockout state
   (5 wrong passwords lock an account for 15 minutes) and how many stock
   movements each user recorded.
   Used by: usp_User_GetForLogin, usp_User_GetById, usp_User_List. */
CREATE OR ALTER VIEW dbo.vw_UserAccounts
AS
SELECT
    u.UserId,
    u.Username,
    u.FullName,
    u.Role,
    u.IsActive,
    u.LastLoginAt,
    u.CreatedAt,
    CAST(CASE WHEN u.LockoutUntil > t.Now THEN 1 ELSE 0 END AS BIT) AS IsLocked,
    CASE WHEN u.LockoutUntil > t.Now THEN (DATEDIFF(SECOND, t.Now, u.LockoutUntil) + 59) / 60 ELSE 0 END AS LockoutMinutes,
    (SELECT COUNT(*) FROM dbo.StockMovements AS m WHERE m.UserId = u.UserId) AS MovementCount
FROM dbo.Users AS u
CROSS JOIN (SELECT CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')) AS Now) AS t;
GO

/* One row per category: number of active items, their stock value and
   how many of them are low or out of stock.
   Used by: usp_Category_List, usp_Dashboard_Breakdown. */
CREATE OR ALTER VIEW dbo.vw_CategorySummary
AS
SELECT
    c.CategoryId,
    c.Name,
    c.Description,
    c.Color,
    c.CreatedAt,
    SUM(CASE WHEN v.ItemId IS NULL THEN 0 ELSE 1 END)                AS ItemCount,
    CAST(SUM(ISNULL(v.StockValue, 0)) AS DECIMAL(16, 2))             AS StockValue,
    SUM(CASE WHEN v.StockStatus IN ('low', 'out') THEN 1 ELSE 0 END) AS AttentionCount
FROM dbo.Categories AS c
LEFT JOIN dbo.vw_ItemStock AS v ON v.CategoryId = c.CategoryId AND v.IsArchived = 0
GROUP BY c.CategoryId, c.Name, c.Description, c.Color, c.CreatedAt;
GO

/* One row per supplier: number of active items, date of the last delivery
   and the value bought in the last 30 days.
   Used by: usp_Supplier_List. */
CREATE OR ALTER VIEW dbo.vw_SupplierSummary
AS
SELECT
    s.SupplierId,
    s.Name,
    s.ContactPerson,
    s.Phone,
    s.Email,
    s.Address,
    s.IsActive,
    s.CreatedAt,
    (SELECT COUNT(*) FROM dbo.Items AS i WHERE i.SupplierId = s.SupplierId AND i.IsArchived = 0) AS ItemCount,
    (SELECT MAX(b.ReceivedAt) FROM dbo.StockBatches AS b WHERE b.SupplierId = s.SupplierId) AS LastDeliveryAt,
    (SELECT CAST(ISNULL(SUM(CAST(b.QuantityReceived AS DECIMAL(16, 2)) * b.UnitCost), 0) AS DECIMAL(16, 2))
       FROM dbo.StockBatches AS b
      WHERE b.SupplierId = s.SupplierId
        AND b.ReceivedAt >= DATEADD(DAY, -30, CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))) AS Purchases30d
FROM dbo.Suppliers AS s;
GO

/* Batches that still have stock, with the item, the supplier, the value
   left and the number of days until the batch expires (NULL = no expiry).
   Used by: usp_Item_Get (batch list), usp_Dashboard_Attention (expiry alerts). */
CREATE OR ALTER VIEW dbo.vw_BatchStock
AS
SELECT
    b.BatchId,
    b.ItemId,
    i.Sku,
    i.Name          AS ItemName,
    i.Unit,
    i.IsArchived    AS ItemIsArchived,
    b.SupplierId,
    s.Name          AS SupplierName,
    b.ReferenceNo,
    b.QuantityReceived,
    b.QuantityRemaining,
    b.UnitCost,
    CAST(CAST(b.QuantityRemaining AS DECIMAL(16, 2)) * b.UnitCost AS DECIMAL(16, 2)) AS RemainingValue,
    b.ExpirationDate,
    b.ReceivedAt,
    DATEDIFF(DAY, t.Today, b.ExpirationDate) AS DaysToExpiry
FROM dbo.StockBatches AS b
JOIN dbo.Items AS i ON i.ItemId = b.ItemId
LEFT JOIN dbo.Suppliers AS s ON s.SupplierId = b.SupplierId
CROSS JOIN (SELECT CAST(SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00') AS DATE) AS Today) AS t
WHERE b.QuantityRemaining > 0;
GO

/* Every stock movement with the item, its category, the user who recorded
   it and, for a stock in, the expiration date of the batch it created.
   Used by: usp_Movement_List, usp_Report_Movements, usp_Item_Get (history). */
CREATE OR ALTER VIEW dbo.vw_MovementDetails
AS
SELECT
    m.MovementId,
    m.MovementDate,
    m.MovementType,
    m.Reason,
    m.Quantity,
    m.UnitCost,
    m.TotalCost,
    m.QuantityBefore,
    m.QuantityAfter,
    m.ReferenceNo,
    m.Notes,
    m.BatchId,
    m.ItemId,
    i.Sku,
    i.Name          AS ItemName,
    i.Unit,
    i.CategoryId,
    c.Name          AS CategoryName,
    c.Color         AS CategoryColor,
    m.UserId,
    u.FullName      AS UserName,
    b.ExpirationDate
FROM dbo.StockMovements AS m
JOIN dbo.Items AS i      ON i.ItemId = m.ItemId
JOIN dbo.Categories AS c ON c.CategoryId = i.CategoryId
JOIN dbo.Users AS u      ON u.UserId = m.UserId
LEFT JOIN dbo.StockBatches AS b ON b.BatchId = m.BatchId AND m.MovementType = 'IN';
GO

/* Stock movement totals per item per day: quantities in and out, and the
   value used (used + sold), purchased and wasted (spoiled, expired, damaged).
   Used by: usp_Item_Get (30-day chart), usp_Dashboard_Trend, usp_Dashboard_Summary. */
CREATE OR ALTER VIEW dbo.vw_DailyItemMovement
AS
SELECT
    m.ItemId,
    CAST(m.MovementDate AS DATE) AS MovementDay,
    SUM(CASE WHEN m.MovementType = 'IN'  THEN m.Quantity ELSE 0 END)  AS InQty,
    SUM(CASE WHEN m.MovementType = 'OUT' THEN m.Quantity ELSE 0 END)  AS OutQty,
    SUM(CASE WHEN m.MovementType = 'IN'  THEN m.TotalCost ELSE 0 END) AS InValue,
    SUM(CASE WHEN m.MovementType = 'OUT' THEN m.TotalCost ELSE 0 END) AS OutValue,
    SUM(CASE WHEN m.MovementType = 'OUT' AND m.Reason IN (N'used', N'sold') THEN m.TotalCost ELSE 0 END) AS UsedValue,
    SUM(CASE WHEN m.MovementType = 'IN'  AND m.Reason = N'purchase' THEN m.TotalCost ELSE 0 END) AS PurchaseValue,
    SUM(CASE WHEN m.MovementType = 'OUT' AND m.Reason IN (N'spoiled', N'expired', N'damaged') THEN m.TotalCost ELSE 0 END) AS WasteValue,
    COUNT(*)                                                          AS MovementCount,
    SUM(CASE WHEN m.MovementType = 'IN'  THEN 1 ELSE 0 END)           AS InCount,
    SUM(CASE WHEN m.MovementType = 'OUT' THEN 1 ELSE 0 END)           AS OutCount
FROM dbo.StockMovements AS m
GROUP BY m.ItemId, CAST(m.MovementDate AS DATE);
GO

/* =====================================================================
   USERS & AUTHENTICATION
   ===================================================================== */

/* Sign-in: the account, its password hash and its lockout state.
   PHP compares the typed password with the hash (password_verify). */
CREATE OR ALTER PROCEDURE dbo.usp_User_GetForLogin
    @Username NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        a.UserId, a.Username, a.FullName, a.Role, u.PasswordHash, a.IsActive,
        a.IsLocked, a.LockoutMinutes
    FROM dbo.vw_UserAccounts AS a
    JOIN dbo.Users AS u ON u.UserId = a.UserId
    WHERE a.Username = LTRIM(RTRIM(@Username));
END
GO

/* 5 failed attempts lock the account for 15 minutes. */
CREATE OR ALTER PROCEDURE dbo.usp_User_RecordLogin
    @UserId  INT,
    @Success BIT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Now DATETIME2(0) = dbo.fn_Now();

    IF @Success = 1
        UPDATE dbo.Users
        SET FailedLoginCount = 0, LockoutUntil = NULL, LastLoginAt = @Now
        WHERE UserId = @UserId;
    ELSE
        UPDATE dbo.Users
        SET FailedLoginCount = CASE WHEN FailedLoginCount + 1 >= 5 THEN 0 ELSE FailedLoginCount + 1 END,
            LockoutUntil     = CASE WHEN FailedLoginCount + 1 >= 5 THEN DATEADD(MINUTE, 15, @Now) ELSE LockoutUntil END
        WHERE UserId = @UserId;
END
GO

/* The signed-in user, read again on every request so that a disabled
   account or a changed role takes effect at once. */
CREATE OR ALTER PROCEDURE dbo.usp_User_GetById
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT UserId, Username, FullName, Role, IsActive, LastLoginAt
    FROM dbo.vw_UserAccounts
    WHERE UserId = @UserId;
END
GO

/* Password hash of an active user, to check the current password before
   the user changes it. */
CREATE OR ALTER PROCEDURE dbo.usp_User_GetPasswordHash
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT PasswordHash FROM dbo.Users WHERE UserId = @UserId AND IsActive = 1;
END
GO

/* User Accounts page: active accounts first, then by role and name. */
CREATE OR ALTER PROCEDURE dbo.usp_User_List
AS
BEGIN
    SET NOCOUNT ON;

    SELECT UserId, Username, FullName, Role, IsActive, LastLoginAt, CreatedAt, IsLocked, MovementCount
    FROM dbo.vw_UserAccounts
    ORDER BY IsActive DESC, CASE Role WHEN 'admin' THEN 1 WHEN 'manager' THEN 2 ELSE 3 END, FullName;
END
GO

/* Creates an account. The password arrives already hashed by PHP (bcrypt),
   so SQL Server never sees the plain password. Returns the new UserId. */
CREATE OR ALTER PROCEDURE dbo.usp_User_Create
    @Username     NVARCHAR(50),
    @FullName     NVARCHAR(100),
    @Role         VARCHAR(20),
    @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Username = LOWER(LTRIM(RTRIM(@Username)));
    SET @FullName = LTRIM(RTRIM(@FullName));

    IF @Username IS NULL OR LEN(@Username) < 3
        THROW 50050, 'Username must be at least 3 characters.', 1;
    IF @FullName IS NULL OR @FullName = N''
        THROW 50051, 'Full name is required.', 1;
    IF @Role NOT IN ('admin', 'manager', 'staff')
        THROW 50052, 'Choose a valid role.', 1;
    IF @PasswordHash IS NULL OR LEN(@PasswordHash) < 50
        THROW 50053, 'Password hash is invalid.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Users WHERE Username = @Username)
        THROW 50054, 'That username is already taken.', 1;

    INSERT dbo.Users (Username, FullName, Role, PasswordHash, CreatedAt)
    VALUES (@Username, @FullName, @Role, @PasswordHash, dbo.fn_Now());

    SELECT CAST(SCOPE_IDENTITY() AS INT) AS UserId;
END
GO

/* Changes a user's name, role or active flag. Users cannot change their own
   role or disable themselves, and at least one active administrator must remain. */
CREATE OR ALTER PROCEDURE dbo.usp_User_Update
    @UserId      INT,
    @FullName    NVARCHAR(100),
    @Role        VARCHAR(20),
    @IsActive    BIT,
    @ActorUserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @FullName = LTRIM(RTRIM(@FullName));

    DECLARE @CurrentRole VARCHAR(20), @CurrentActive BIT;
    SELECT @CurrentRole = Role, @CurrentActive = IsActive FROM dbo.Users WHERE UserId = @UserId;

    IF @CurrentRole IS NULL
        THROW 50055, 'User not found.', 1;
    IF @FullName IS NULL OR @FullName = N''
        THROW 50051, 'Full name is required.', 1;
    IF @Role NOT IN ('admin', 'manager', 'staff')
        THROW 50052, 'Choose a valid role.', 1;
    IF @UserId = @ActorUserId AND (@Role <> @CurrentRole OR @IsActive = 0)
        THROW 50056, 'You cannot change your own role or deactivate your own account.', 1;
    IF @CurrentRole = 'admin' AND @CurrentActive = 1 AND (@Role <> 'admin' OR @IsActive = 0)
       AND NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserId <> @UserId AND Role = 'admin' AND IsActive = 1)
        THROW 50057, 'At least one active administrator is required.', 1;

    UPDATE dbo.Users
    SET FullName = @FullName, Role = @Role, IsActive = @IsActive
    WHERE UserId = @UserId;

    SELECT @UserId AS UserId;
END
GO

/* Sets a new password hash and clears any lockout. */
CREATE OR ALTER PROCEDURE dbo.usp_User_SetPassword
    @UserId       INT,
    @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    IF @PasswordHash IS NULL OR LEN(@PasswordHash) < 50
        THROW 50053, 'Password hash is invalid.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserId = @UserId)
        THROW 50055, 'User not found.', 1;

    UPDATE dbo.Users
    SET PasswordHash = @PasswordHash, FailedLoginCount = 0, LockoutUntil = NULL
    WHERE UserId = @UserId;

    SELECT @UserId AS UserId;
END
GO

/* =====================================================================
   LOOKUPS, CATEGORIES & SUPPLIERS
   ===================================================================== */

/* Options for drop-downs: result set 1 = categories, 2 = active suppliers. */
CREATE OR ALTER PROCEDURE dbo.usp_Lookup_Options
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CategoryId, Name, Color FROM dbo.Categories ORDER BY Name;
    SELECT SupplierId, Name FROM dbo.Suppliers WHERE IsActive = 1 ORDER BY Name;
END
GO

/* Categories page: every category with its item count, stock value and
   number of items that need reordering. */
CREATE OR ALTER PROCEDURE dbo.usp_Category_List
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CategoryId, Name, Description, Color, CreatedAt, ItemCount, StockValue, AttentionCount
    FROM dbo.vw_CategorySummary
    ORDER BY Name;
END
GO

/* Insert when @CategoryId is NULL, otherwise update. */
CREATE OR ALTER PROCEDURE dbo.usp_Category_Save
    @CategoryId  INT = NULL,
    @Name        NVARCHAR(60),
    @Description NVARCHAR(255) = NULL,
    @Color       CHAR(7) = '#71717A'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Name = LTRIM(RTRIM(@Name));
    SET @Description = NULLIF(LTRIM(RTRIM(@Description)), N'');
    SET @Color = UPPER(ISNULL(@Color, '#71717A'));

    IF @Name IS NULL OR @Name = N''
        THROW 50100, 'Category name is required.', 1;
    IF @Color NOT LIKE '#[0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F]'
        THROW 50101, 'Color must be a hex value such as #7C4A2D.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Categories WHERE Name = @Name AND (@CategoryId IS NULL OR CategoryId <> @CategoryId))
        THROW 50102, 'A category with this name already exists.', 1;

    IF @CategoryId IS NULL
    BEGIN
        INSERT dbo.Categories (Name, Description, Color, CreatedAt)
        VALUES (@Name, @Description, @Color, dbo.fn_Now());
        SET @CategoryId = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE CategoryId = @CategoryId)
            THROW 50103, 'Category not found.', 1;
        UPDATE dbo.Categories
        SET Name = @Name, Description = @Description, Color = @Color
        WHERE CategoryId = @CategoryId;
    END

    SELECT @CategoryId AS CategoryId;
END
GO

/* Deletes a category, but only when no item (active or archived) uses it. */
CREATE OR ALTER PROCEDURE dbo.usp_Category_Delete
    @CategoryId INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE CategoryId = @CategoryId)
        THROW 50103, 'Category not found.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Items WHERE CategoryId = @CategoryId)
        THROW 50104, 'This category still has items (including archived ones). Move them to another category first.', 1;

    DELETE dbo.Categories WHERE CategoryId = @CategoryId;
    SELECT @CategoryId AS CategoryId;
END
GO

/* Suppliers page: suppliers with their item count, last delivery and
   purchases in the last 30 days. @Search matches the name, contact person,
   email or phone; [, % and _ in the search text are treated as normal characters. */
CREATE OR ALTER PROCEDURE dbo.usp_Supplier_List
    @Search NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Like NVARCHAR(110) = NULL;
    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), N'');
    IF @Search IS NOT NULL
        SET @Like = N'%' + REPLACE(REPLACE(REPLACE(@Search, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';

    SELECT
        SupplierId, Name, ContactPerson, Phone, Email, Address, IsActive, CreatedAt,
        ItemCount, LastDeliveryAt, Purchases30d
    FROM dbo.vw_SupplierSummary
    WHERE @Like IS NULL OR Name LIKE @Like OR ContactPerson LIKE @Like OR Email LIKE @Like OR Phone LIKE @Like
    ORDER BY IsActive DESC, Name;
END
GO

/* Insert when @SupplierId is NULL, otherwise update. */
CREATE OR ALTER PROCEDURE dbo.usp_Supplier_Save
    @SupplierId    INT = NULL,
    @Name          NVARCHAR(100),
    @ContactPerson NVARCHAR(100) = NULL,
    @Phone         NVARCHAR(30) = NULL,
    @Email         NVARCHAR(100) = NULL,
    @Address       NVARCHAR(255) = NULL,
    @IsActive      BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Name = LTRIM(RTRIM(@Name));
    SET @ContactPerson = NULLIF(LTRIM(RTRIM(@ContactPerson)), N'');
    SET @Phone = NULLIF(LTRIM(RTRIM(@Phone)), N'');
    SET @Email = NULLIF(LOWER(LTRIM(RTRIM(@Email))), N'');
    SET @Address = NULLIF(LTRIM(RTRIM(@Address)), N'');

    IF @Name IS NULL OR @Name = N''
        THROW 50110, 'Supplier name is required.', 1;
    IF @Email IS NOT NULL AND @Email NOT LIKE N'_%@_%._%'
        THROW 50111, 'Enter a valid email address.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Suppliers WHERE Name = @Name AND (@SupplierId IS NULL OR SupplierId <> @SupplierId))
        THROW 50112, 'A supplier with this name already exists.', 1;

    IF @SupplierId IS NULL
    BEGIN
        INSERT dbo.Suppliers (Name, ContactPerson, Phone, Email, Address, IsActive, CreatedAt)
        VALUES (@Name, @ContactPerson, @Phone, @Email, @Address, ISNULL(@IsActive, 1), dbo.fn_Now());
        SET @SupplierId = SCOPE_IDENTITY();
    END
    ELSE
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
            THROW 50113, 'Supplier not found.', 1;
        UPDATE dbo.Suppliers
        SET Name = @Name, ContactPerson = @ContactPerson, Phone = @Phone, Email = @Email,
            Address = @Address, IsActive = ISNULL(@IsActive, IsActive)
        WHERE SupplierId = @SupplierId;
    END

    SELECT @SupplierId AS SupplierId;
END
GO

/* Deletes a supplier that was never used. A supplier with items or deliveries
   is kept for the history and can only be marked inactive. */
CREATE OR ALTER PROCEDURE dbo.usp_Supplier_Delete
    @SupplierId INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
        THROW 50113, 'Supplier not found.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Items WHERE SupplierId = @SupplierId)
       OR EXISTS (SELECT 1 FROM dbo.StockBatches WHERE SupplierId = @SupplierId)
        THROW 50114, 'This supplier is linked to items or deliveries. Mark it inactive instead of deleting it.', 1;

    DELETE dbo.Suppliers WHERE SupplierId = @SupplierId;
    SELECT @SupplierId AS SupplierId;
END
GO

/* =====================================================================
   STOCK MOVEMENTS
   ===================================================================== */

/* Receives stock as a new batch.
   @Reason: purchase | opening | return | adjustment
   Joins the caller's transaction when one is open (used by usp_Item_Create). */
CREATE OR ALTER PROCEDURE dbo.usp_Stock_In
    @ItemId         INT,
    @Quantity       INT,
    @UnitCost       DECIMAL(12, 2) = NULL,
    @ExpirationDate DATE = NULL,
    @SupplierId     INT = NULL,
    @ReferenceNo    NVARCHAR(50) = NULL,
    @Notes          NVARCHAR(255) = NULL,
    @Reason         NVARCHAR(30) = N'purchase',
    @MovementDate   DATETIME2(0) = NULL,
    @UserId         INT,
    @Silent         BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Now DATETIME2(0) = dbo.fn_Now();
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @Before INT, @Cost DECIMAL(12, 2), @Archived BIT, @BatchId INT, @MovementId BIGINT;

    SET @MovementDate = ISNULL(@MovementDate, @Now);
    SET @ReferenceNo = NULLIF(LTRIM(RTRIM(@ReferenceNo)), N'');
    SET @Notes = NULLIF(LTRIM(RTRIM(@Notes)), N'');
    SET @Reason = ISNULL(@Reason, N'purchase');

    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50020, 'Quantity must be a whole number greater than zero.', 1;
    IF @Quantity > 1000000
        THROW 50021, 'Quantity is too large.', 1;
    IF @UnitCost IS NOT NULL AND (@UnitCost < 0 OR @UnitCost > 1000000)
        THROW 50005, 'Unit cost must be between 0 and 1,000,000.', 1;
    IF @MovementDate > DATEADD(MINUTE, 5, @Now)
        THROW 50022, 'The received date cannot be in the future.', 1;
    IF @ExpirationDate IS NOT NULL AND @ExpirationDate < CAST(@MovementDate AS DATE)
        THROW 50023, 'The expiration date is earlier than the received date.', 1;
    IF @Reason NOT IN (N'purchase', N'opening', N'return', N'adjustment')
        THROW 50024, 'Unknown stock-in reason.', 1;
    IF @SupplierId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId)
        THROW 50004, 'Choose a valid supplier.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserId = @UserId AND IsActive = 1)
        THROW 50090, 'Your account is not active.', 1;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        SELECT @Before = QuantityOnHand, @Cost = UnitCost, @Archived = IsArchived
        FROM dbo.Items WITH (UPDLOCK, HOLDLOCK)
        WHERE ItemId = @ItemId;

        IF @Before IS NULL
            THROW 50030, 'Item not found.', 1;
        IF @Archived = 1
            THROW 50031, 'This item is archived. Restore it before recording stock.', 1;

        SET @Cost = ISNULL(@UnitCost, @Cost);

        INSERT dbo.StockBatches (ItemId, SupplierId, ReferenceNo, QuantityReceived, QuantityRemaining,
                                 UnitCost, ExpirationDate, ReceivedAt)
        VALUES (@ItemId, @SupplierId, @ReferenceNo, @Quantity, @Quantity, @Cost, @ExpirationDate, @MovementDate);
        SET @BatchId = SCOPE_IDENTITY();

        UPDATE dbo.Items
        SET QuantityOnHand = QuantityOnHand + @Quantity,
            UnitCost = @Cost,
            UpdatedAt = @Now,
            UpdatedBy = @UserId
        WHERE ItemId = @ItemId;

        INSERT dbo.StockMovements (ItemId, BatchId, MovementType, Reason, Quantity, UnitCost, TotalCost,
                                   QuantityBefore, QuantityAfter, ReferenceNo, Notes, MovementDate, UserId, CreatedAt)
        VALUES (@ItemId, @BatchId, 'IN', @Reason, @Quantity, @Cost, @Quantity * @Cost,
                @Before, @Before + @Quantity, @ReferenceNo, @Notes, @MovementDate, @UserId, @Now);
        SET @MovementId = SCOPE_IDENTITY();

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    IF @Silent = 0
        SELECT @MovementId AS MovementId, @BatchId AS BatchId,
               @Before AS QuantityBefore, @Before + @Quantity AS QuantityAfter;
END
GO

/* Removes stock, consuming batches First-Expired-First-Out.
   @Reason: used | sold | spoiled | expired | damaged | adjustment | returned */
CREATE OR ALTER PROCEDURE dbo.usp_Stock_Out
    @ItemId       INT,
    @Quantity     INT,
    @Reason       NVARCHAR(30) = N'used',
    @Notes        NVARCHAR(255) = NULL,
    @ReferenceNo  NVARCHAR(50) = NULL,
    @MovementDate DATETIME2(0) = NULL,
    @UserId       INT,
    @Silent       BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Now DATETIME2(0) = dbo.fn_Now();
    DECLARE @OwnTran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @Before INT, @Archived BIT, @Unit NVARCHAR(20), @MovementId BIGINT,
            @TotalCost DECIMAL(16, 2), @Taken INT, @SingleBatch INT, @Message NVARCHAR(300);
    DECLARE @Take TABLE (BatchId INT PRIMARY KEY, Qty INT NOT NULL, UnitCost DECIMAL(12, 2) NOT NULL);

    SET @MovementDate = ISNULL(@MovementDate, @Now);
    SET @Notes = NULLIF(LTRIM(RTRIM(@Notes)), N'');
    SET @ReferenceNo = NULLIF(LTRIM(RTRIM(@ReferenceNo)), N'');
    SET @Reason = ISNULL(@Reason, N'used');

    IF @Quantity IS NULL OR @Quantity <= 0
        THROW 50020, 'Quantity must be a whole number greater than zero.', 1;
    IF @MovementDate > DATEADD(MINUTE, 5, @Now)
        THROW 50022, 'The date cannot be in the future.', 1;
    IF @Reason NOT IN (N'used', N'sold', N'spoiled', N'expired', N'damaged', N'adjustment', N'returned')
        THROW 50025, 'Unknown stock-out reason.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Users WHERE UserId = @UserId AND IsActive = 1)
        THROW 50090, 'Your account is not active.', 1;

    BEGIN TRY
        IF @OwnTran = 1 BEGIN TRANSACTION;

        SELECT @Before = QuantityOnHand, @Archived = IsArchived, @Unit = Unit
        FROM dbo.Items WITH (UPDLOCK, HOLDLOCK)
        WHERE ItemId = @ItemId;

        IF @Before IS NULL
            THROW 50030, 'Item not found.', 1;
        IF @Archived = 1
            THROW 50031, 'This item is archived. Restore it before recording stock.', 1;
        IF @Quantity > @Before
        BEGIN
            SET @Message = CONCAT(N'Not enough stock. Only ', @Before, N' ', @Unit, N' available.');
            THROW 50040, @Message, 1;
        END

        ;WITH ordered AS
        (
            SELECT
                BatchId, QuantityRemaining, UnitCost,
                SUM(QuantityRemaining) OVER (
                    ORDER BY CASE WHEN ExpirationDate IS NULL THEN 1 ELSE 0 END, ExpirationDate, ReceivedAt, BatchId
                    ROWS UNBOUNDED PRECEDING) AS RunningTotal
            FROM dbo.StockBatches WITH (UPDLOCK, HOLDLOCK)
            WHERE ItemId = @ItemId AND QuantityRemaining > 0
        )
        INSERT @Take (BatchId, Qty, UnitCost)
        SELECT
            BatchId,
            CASE WHEN RunningTotal <= @Quantity THEN QuantityRemaining
                 ELSE @Quantity - (RunningTotal - QuantityRemaining) END,
            UnitCost
        FROM ordered
        WHERE RunningTotal - QuantityRemaining < @Quantity;

        SELECT @Taken = ISNULL(SUM(Qty), 0),
               @TotalCost = ISNULL(SUM(CAST(Qty AS DECIMAL(16, 2)) * UnitCost), 0),
               @SingleBatch = CASE WHEN COUNT(*) = 1 THEN MIN(BatchId) END
        FROM @Take;

        IF @Taken <> @Quantity
            THROW 50041, 'Batch records do not match the item quantity. Ask an administrator to check this item.', 1;

        UPDATE b
        SET b.QuantityRemaining = b.QuantityRemaining - t.Qty
        FROM dbo.StockBatches AS b
        JOIN @Take AS t ON t.BatchId = b.BatchId;

        UPDATE dbo.Items
        SET QuantityOnHand = QuantityOnHand - @Quantity, UpdatedAt = @Now, UpdatedBy = @UserId
        WHERE ItemId = @ItemId;

        INSERT dbo.StockMovements (ItemId, BatchId, MovementType, Reason, Quantity, UnitCost, TotalCost,
                                   QuantityBefore, QuantityAfter, ReferenceNo, Notes, MovementDate, UserId, CreatedAt)
        VALUES (@ItemId, @SingleBatch, 'OUT', @Reason, @Quantity, CAST(@TotalCost / @Quantity AS DECIMAL(12, 2)),
                @TotalCost, @Before, @Before - @Quantity, @ReferenceNo, @Notes, @MovementDate, @UserId, @Now);
        SET @MovementId = SCOPE_IDENTITY();

        INSERT dbo.StockMovementBatches (MovementId, BatchId, Quantity, UnitCost)
        SELECT @MovementId, BatchId, Qty, UnitCost FROM @Take;

        IF @OwnTran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    IF @Silent = 0
        SELECT @MovementId AS MovementId, @Before AS QuantityBefore,
               @Before - @Quantity AS QuantityAfter, @TotalCost AS TotalCost;
END
GO

/* =====================================================================
   ITEMS
   ===================================================================== */

/* Paged item list.
   @Status: all | ok | low | out | expiring | archived
   @SortBy: name | sku | category | quantity | value | expiry | updated
   Result set 1 = rows of the requested page, 2 = counts per status tab. */
CREATE OR ALTER PROCEDURE dbo.usp_Item_List
    @Search     NVARCHAR(100) = NULL,
    @CategoryId INT = NULL,
    @SupplierId INT = NULL,
    @Status     VARCHAR(20) = 'all',
    @SortBy     VARCHAR(20) = 'name',
    @SortDir    VARCHAR(4) = 'asc',
    @Page       INT = 1,
    @PageSize   INT = 12
AS
BEGIN
    SET NOCOUNT ON;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), N'');
    SET @Status = ISNULL(@Status, 'all');
    SET @SortBy = ISNULL(@SortBy, 'name');
    SET @SortDir = CASE WHEN @SortDir = 'desc' THEN 'desc' ELSE 'asc' END;
    IF @Page IS NULL OR @Page < 1 SET @Page = 1;
    IF @PageSize IS NULL OR @PageSize < 1 SET @PageSize = 12;
    IF @PageSize > 100 SET @PageSize = 100;

    DECLARE @Like NVARCHAR(110) = NULL;
    IF @Search IS NOT NULL
        SET @Like = N'%' + REPLACE(REPLACE(REPLACE(@Search, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';

    SELECT v.*
    INTO #Base
    FROM dbo.vw_ItemStock AS v
    WHERE (@Like IS NULL OR v.Name LIKE @Like OR v.Sku LIKE @Like OR v.Description LIKE @Like)
      AND (@CategoryId IS NULL OR v.CategoryId = @CategoryId)
      AND (@SupplierId IS NULL OR v.SupplierId = @SupplierId);

    SELECT
        ItemId, Sku, Name, CategoryId, CategoryName, CategoryColor, SupplierId, SupplierName,
        Unit, UnitCost, ReorderLevel, QuantityOnHand, StockValue, NextExpiry, ExpiringQty, ExpiredQty,
        StockStatus, IsArchived, UpdatedAt
    FROM #Base
    WHERE (@Status = 'archived' AND IsArchived = 1)
       OR (@Status <> 'archived' AND IsArchived = 0 AND
            (   @Status = 'all'
             OR (@Status IN ('ok', 'low', 'out') AND StockStatus = @Status)
             OR (@Status = 'expiring' AND (ExpiringQty > 0 OR ExpiredQty > 0))))
    ORDER BY
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'name'     THEN Name END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'name'     THEN Name END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'sku'      THEN Sku END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'sku'      THEN Sku END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'category' THEN CategoryName END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'category' THEN CategoryName END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'quantity' THEN QuantityOnHand END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'quantity' THEN QuantityOnHand END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'value'    THEN StockValue END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'value'    THEN StockValue END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'expiry'   THEN ISNULL(NextExpiry, '9999-12-31') END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'expiry'   THEN NextExpiry END DESC,
        CASE WHEN @SortDir = 'asc'  AND @SortBy = 'updated'  THEN UpdatedAt END ASC,
        CASE WHEN @SortDir = 'desc' AND @SortBy = 'updated'  THEN UpdatedAt END DESC,
        Name ASC
    OFFSET (@Page - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;

    SELECT
        ISNULL(SUM(CASE WHEN IsArchived = 0 THEN 1 ELSE 0 END), 0) AS AllCount,
        ISNULL(SUM(CASE WHEN IsArchived = 0 AND StockStatus = 'ok'  THEN 1 ELSE 0 END), 0) AS OkCount,
        ISNULL(SUM(CASE WHEN IsArchived = 0 AND StockStatus = 'low' THEN 1 ELSE 0 END), 0) AS LowCount,
        ISNULL(SUM(CASE WHEN IsArchived = 0 AND StockStatus = 'out' THEN 1 ELSE 0 END), 0) AS OutCount,
        ISNULL(SUM(CASE WHEN IsArchived = 0 AND (ExpiringQty > 0 OR ExpiredQty > 0) THEN 1 ELSE 0 END), 0) AS ExpiringCount,
        ISNULL(SUM(CASE WHEN IsArchived = 1 THEN 1 ELSE 0 END), 0) AS ArchivedCount
    FROM #Base;
END
GO

/* Active items for pickers (stock in / stock out dialogs). */
CREATE OR ALTER PROCEDURE dbo.usp_Item_Options
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        v.ItemId, v.Sku, v.Name, v.Unit, v.QuantityOnHand, v.ReorderLevel, v.UnitCost, v.SupplierId,
        v.CategoryColor, v.StockStatus,
        CASE WHEN v.ReorderLevel * 2 > CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) THEN v.ReorderLevel * 2
             ELSE CAST(CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) AS INT) END - v.QuantityOnHand AS SuggestedOrderQty
    FROM dbo.vw_ItemStock AS v
    LEFT JOIN dbo.fn_ItemUsage(30) AS u ON u.ItemId = v.ItemId
    WHERE v.IsArchived = 0
    ORDER BY v.Name;
END
GO

/* Item detail.
   Result sets: 1 = item + usage insight, 2 = open batches,
                3 = latest movements, 4 = daily in/out for the last 30 days. */
CREATE OR ALTER PROCEDURE dbo.usp_Item_Get
    @ItemId INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Today DATE = CAST(dbo.fn_Now() AS DATE);

    SELECT
        v.ItemId, v.Sku, v.Name, v.CategoryId, v.CategoryName, v.CategoryColor, v.SupplierId, v.SupplierName,
        v.Unit, v.UnitCost, v.ReorderLevel, v.QuantityOnHand, v.StockValue, v.NextExpiry, v.ExpiringQty,
        v.ExpiredQty, v.StockStatus, v.Description, v.IsArchived, v.CreatedAt, v.UpdatedAt,
        cu.FullName AS CreatedByName,
        uu.FullName AS UpdatedByName,
        CAST(ISNULL(u.AvgDailyUsage, 0) AS DECIMAL(12, 2)) AS AvgDailyUsage,
        ISNULL(u.OutQty, 0) AS Used30d,
        CASE WHEN u.AvgDailyUsage > 0 THEN CAST(FLOOR(v.QuantityOnHand / u.AvgDailyUsage) AS INT) END AS DaysOfCover,
        s.Target - v.QuantityOnHand AS SuggestedOrderQty
    FROM dbo.vw_ItemStock AS v
    JOIN dbo.Items AS i ON i.ItemId = v.ItemId
    LEFT JOIN dbo.Users AS cu ON cu.UserId = i.CreatedBy
    LEFT JOIN dbo.Users AS uu ON uu.UserId = i.UpdatedBy
    LEFT JOIN dbo.fn_ItemUsage(30) AS u ON u.ItemId = v.ItemId
    CROSS APPLY (SELECT CASE
                     WHEN v.QuantityOnHand > v.ReorderLevel THEN v.QuantityOnHand
                     WHEN v.ReorderLevel * 2 > CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) THEN v.ReorderLevel * 2
                     ELSE CAST(CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) AS INT)
                 END AS Target) AS s
    WHERE v.ItemId = @ItemId;

    SELECT
        BatchId, ReferenceNo, SupplierId, SupplierName, QuantityReceived, QuantityRemaining,
        UnitCost, ExpirationDate, ReceivedAt, DaysToExpiry
    FROM dbo.vw_BatchStock
    WHERE ItemId = @ItemId
    ORDER BY CASE WHEN ExpirationDate IS NULL THEN 1 ELSE 0 END, ExpirationDate, ReceivedAt, BatchId;

    SELECT TOP (15)
        MovementId, MovementType, Reason, Quantity, UnitCost, TotalCost,
        QuantityBefore, QuantityAfter, ReferenceNo, Notes, MovementDate, UserName
    FROM dbo.vw_MovementDetails
    WHERE ItemId = @ItemId
    ORDER BY MovementDate DESC, MovementId DESC;

    -- The last 30 days, including days without movements (they show 0).
    ;WITH d10 AS (SELECT v FROM (VALUES (0), (1), (2), (3), (4), (5), (6), (7), (8), (9)) AS t (v)),
    days AS (SELECT DATEADD(DAY, -(a.v + b.v * 10), @Today) AS DayDate
             FROM d10 AS a CROSS JOIN d10 AS b
             WHERE a.v + b.v * 10 < 30)
    SELECT
        d.DayDate,
        ISNULL(m.InQty, 0)  AS InQty,
        ISNULL(m.OutQty, 0) AS OutQty
    FROM days AS d
    LEFT JOIN dbo.vw_DailyItemMovement AS m ON m.ItemId = @ItemId AND m.MovementDay = d.DayDate
    ORDER BY d.DayDate;
END
GO

/* Creates an item. A positive @InitialQuantity is recorded as an
   "opening stock" delivery so the audit trail starts at zero. */
CREATE OR ALTER PROCEDURE dbo.usp_Item_Create
    @Sku             VARCHAR(40) = NULL,
    @Name            NVARCHAR(120),
    @CategoryId      INT,
    @SupplierId      INT = NULL,
    @Unit            NVARCHAR(20),
    @UnitCost        DECIMAL(12, 2),
    @ReorderLevel    INT = 0,
    @Description     NVARCHAR(500) = NULL,
    @InitialQuantity INT = 0,
    @ExpirationDate  DATE = NULL,
    @UserId          INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Now DATETIME2(0) = dbo.fn_Now();
    DECLARE @ItemId INT;
    SET @Name = LTRIM(RTRIM(@Name));
    SET @Sku = NULLIF(UPPER(LTRIM(RTRIM(@Sku))), '');
    SET @Unit = LTRIM(RTRIM(@Unit));
    SET @Description = NULLIF(LTRIM(RTRIM(@Description)), N'');
    SET @InitialQuantity = ISNULL(@InitialQuantity, 0);
    SET @ReorderLevel = ISNULL(@ReorderLevel, 0);

    IF @Name IS NULL OR @Name = N''
        THROW 50001, 'Item name is required.', 1;
    IF @Unit IS NULL OR @Unit = N''
        THROW 50002, 'Unit is required.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE CategoryId = @CategoryId)
        THROW 50003, 'Choose a valid category.', 1;
    IF @SupplierId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1)
        THROW 50004, 'Choose an active supplier.', 1;
    IF @UnitCost IS NULL OR @UnitCost < 0 OR @UnitCost > 1000000
        THROW 50005, 'Unit cost must be between 0 and 1,000,000.', 1;
    IF @ReorderLevel < 0
        THROW 50006, 'Reorder level cannot be negative.', 1;
    IF @InitialQuantity < 0
        THROW 50007, 'Opening quantity cannot be negative.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Items WHERE Name = @Name)
        THROW 50010, 'An item with this name already exists.', 1;
    IF @Sku IS NOT NULL AND EXISTS (SELECT 1 FROM dbo.Items WHERE Sku = @Sku)
        THROW 50011, 'This SKU is already used by another item.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT dbo.Items (Sku, Name, CategoryId, SupplierId, Unit, UnitCost, ReorderLevel, Description,
                          CreatedAt, CreatedBy, UpdatedAt, UpdatedBy)
        VALUES (ISNULL(@Sku, CONCAT('TMP-', NEWID())), @Name, @CategoryId, @SupplierId, @Unit, @UnitCost,
                @ReorderLevel, @Description, @Now, @UserId, @Now, @UserId);
        SET @ItemId = SCOPE_IDENTITY();

        IF @Sku IS NULL
            UPDATE dbo.Items SET Sku = CONCAT('CM-', RIGHT(CONCAT('00000', @ItemId), 5)) WHERE ItemId = @ItemId;

        IF @InitialQuantity > 0
            EXEC dbo.usp_Stock_In
                @ItemId = @ItemId, @Quantity = @InitialQuantity, @UnitCost = @UnitCost,
                @ExpirationDate = @ExpirationDate, @SupplierId = @SupplierId, @Reason = N'opening',
                @Notes = N'Opening stock', @UserId = @UserId, @Silent = 1;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    SELECT ItemId, Sku FROM dbo.Items WHERE ItemId = @ItemId;
END
GO

/* Updates item master data. Quantity is not editable here. */
CREATE OR ALTER PROCEDURE dbo.usp_Item_Update
    @ItemId       INT,
    @Sku          VARCHAR(40),
    @Name         NVARCHAR(120),
    @CategoryId   INT,
    @SupplierId   INT = NULL,
    @Unit         NVARCHAR(20),
    @UnitCost     DECIMAL(12, 2),
    @ReorderLevel INT,
    @Description  NVARCHAR(500) = NULL,
    @UserId       INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @CurrentSupplier INT, @Found BIT = 0;
    SET @Name = LTRIM(RTRIM(@Name));
    SET @Sku = UPPER(LTRIM(RTRIM(@Sku)));
    SET @Unit = LTRIM(RTRIM(@Unit));
    SET @Description = NULLIF(LTRIM(RTRIM(@Description)), N'');

    SELECT @Found = 1, @CurrentSupplier = SupplierId FROM dbo.Items WHERE ItemId = @ItemId;

    IF @Found = 0
        THROW 50030, 'Item not found.', 1;
    IF @Name IS NULL OR @Name = N''
        THROW 50001, 'Item name is required.', 1;
    IF @Sku IS NULL OR @Sku = ''
        THROW 50008, 'SKU is required.', 1;
    IF @Unit IS NULL OR @Unit = N''
        THROW 50002, 'Unit is required.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Categories WHERE CategoryId = @CategoryId)
        THROW 50003, 'Choose a valid category.', 1;
    IF @SupplierId IS NOT NULL AND ISNULL(@CurrentSupplier, -1) <> @SupplierId
       AND NOT EXISTS (SELECT 1 FROM dbo.Suppliers WHERE SupplierId = @SupplierId AND IsActive = 1)
        THROW 50004, 'Choose an active supplier.', 1;
    IF @UnitCost IS NULL OR @UnitCost < 0 OR @UnitCost > 1000000
        THROW 50005, 'Unit cost must be between 0 and 1,000,000.', 1;
    IF @ReorderLevel IS NULL OR @ReorderLevel < 0
        THROW 50006, 'Reorder level cannot be negative.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Items WHERE Name = @Name AND ItemId <> @ItemId)
        THROW 50010, 'An item with this name already exists.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Items WHERE Sku = @Sku AND ItemId <> @ItemId)
        THROW 50011, 'This SKU is already used by another item.', 1;

    UPDATE dbo.Items
    SET Sku = @Sku, Name = @Name, CategoryId = @CategoryId, SupplierId = @SupplierId, Unit = @Unit,
        UnitCost = @UnitCost, ReorderLevel = @ReorderLevel, Description = @Description,
        UpdatedAt = dbo.fn_Now(), UpdatedBy = @UserId
    WHERE ItemId = @ItemId;

    SELECT @ItemId AS ItemId;
END
GO

/* Archive (soft delete) or restore an item. History is kept.
   An item must have zero stock before it can be archived. */
CREATE OR ALTER PROCEDURE dbo.usp_Item_SetArchived
    @ItemId   INT,
    @Archived BIT,
    @UserId   INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Qty INT, @Unit NVARCHAR(20), @Message NVARCHAR(300);
    SELECT @Qty = QuantityOnHand, @Unit = Unit FROM dbo.Items WHERE ItemId = @ItemId;

    IF @Qty IS NULL
        THROW 50030, 'Item not found.', 1;
    IF @Archived = 1 AND @Qty > 0
    BEGIN
        SET @Message = CONCAT(N'This item still has ', @Qty, N' ', @Unit,
                              N' in stock. Record a stock out for the remaining quantity before archiving it.');
        THROW 50032, @Message, 1;
    END

    UPDATE dbo.Items
    SET IsArchived = @Archived, UpdatedAt = dbo.fn_Now(), UpdatedBy = @UserId
    WHERE ItemId = @ItemId;

    SELECT @ItemId AS ItemId;
END
GO

/* =====================================================================
   MOVEMENT LOG
   ===================================================================== */

/* Movement log with filters. Result set 1 = page rows, 2 = totals.
   @Reason accepts a single reason, or the groups 'usage' (used + sold) and 'waste' (spoiled + expired + damaged). */
CREATE OR ALTER PROCEDURE dbo.usp_Movement_List
    @DateFrom   DATE = NULL,
    @DateTo     DATE = NULL,
    @Type       VARCHAR(3) = NULL,
    @Reason     NVARCHAR(30) = NULL,
    @ItemId     INT = NULL,
    @CategoryId INT = NULL,
    @UserId     INT = NULL,
    @Search     NVARCHAR(100) = NULL,
    @Page       INT = 1,
    @PageSize   INT = 20
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @From DATETIME2(0) = CAST(ISNULL(@DateFrom, '2000-01-01') AS DATETIME2(0));
    DECLARE @To   DATETIME2(0) = DATEADD(DAY, 1, CAST(ISNULL(@DateTo, '9998-12-30') AS DATETIME2(0)));
    DECLARE @Like NVARCHAR(110) = NULL;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), N'');
    SET @Type = NULLIF(@Type, '');
    SET @Reason = NULLIF(@Reason, N'');
    IF @Search IS NOT NULL
        SET @Like = N'%' + REPLACE(REPLACE(REPLACE(@Search, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';
    IF @Page IS NULL OR @Page < 1 SET @Page = 1;
    IF @PageSize IS NULL OR @PageSize < 1 SET @PageSize = 20;
    IF @PageSize > 100 SET @PageSize = 100;

    -- 1. The ids of every movement that matches the filters
    SELECT v.MovementId
    INTO #Ids
    FROM dbo.vw_MovementDetails AS v
    WHERE v.MovementDate >= @From AND v.MovementDate < @To
      AND (@Type IS NULL OR v.MovementType = @Type)
      AND (@Reason IS NULL OR v.Reason = @Reason
           OR (@Reason = N'usage' AND v.Reason IN (N'used', N'sold'))
           OR (@Reason = N'waste' AND v.Reason IN (N'spoiled', N'expired', N'damaged')))
      AND (@ItemId IS NULL OR v.ItemId = @ItemId)
      AND (@CategoryId IS NULL OR v.CategoryId = @CategoryId)
      AND (@UserId IS NULL OR v.UserId = @UserId)
      AND (@Like IS NULL OR v.ItemName LIKE @Like OR v.Sku LIKE @Like OR v.Notes LIKE @Like OR v.ReferenceNo LIKE @Like);

    -- 2. One page of them, newest first
    SELECT
        v.MovementId, v.MovementDate, v.MovementType, v.Reason, v.Quantity, v.UnitCost, v.TotalCost,
        v.QuantityBefore, v.QuantityAfter, v.ReferenceNo, v.Notes, v.BatchId,
        v.ItemId, v.Sku, v.ItemName, v.Unit,
        v.CategoryName, v.CategoryColor,
        v.UserName,
        v.ExpirationDate
    FROM #Ids AS x
    JOIN dbo.vw_MovementDetails AS v ON v.MovementId = x.MovementId
    ORDER BY v.MovementDate DESC, v.MovementId DESC
    OFFSET (@Page - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;

    -- 3. Totals of all matching movements (not only this page)
    SELECT
        COUNT(*) AS TotalRows,
        ISNULL(SUM(CASE WHEN v.MovementType = 'IN'  THEN v.Quantity ELSE 0 END), 0) AS InQty,
        ISNULL(SUM(CASE WHEN v.MovementType = 'OUT' THEN v.Quantity ELSE 0 END), 0) AS OutQty,
        CAST(ISNULL(SUM(CASE WHEN v.MovementType = 'IN'  THEN v.TotalCost ELSE 0 END), 0) AS DECIMAL(16, 2)) AS InValue,
        CAST(ISNULL(SUM(CASE WHEN v.MovementType = 'OUT' THEN v.TotalCost ELSE 0 END), 0) AS DECIMAL(16, 2)) AS OutValue,
        CAST(ISNULL(SUM(CASE WHEN v.MovementType = 'OUT' AND v.Reason IN (N'spoiled', N'expired', N'damaged')
                             THEN v.TotalCost ELSE 0 END), 0) AS DECIMAL(16, 2)) AS WasteValue
    FROM #Ids AS x
    JOIN dbo.vw_MovementDetails AS v ON v.MovementId = x.MovementId;
END
GO

/* =====================================================================
   DASHBOARD & REPORTS
   ===================================================================== */

/* Headline numbers. "7d" = today and the 6 days before it;
   "Prev7d" = the 7 days before that. Inventory value 7 days ago is
   rebuilt from the movement log (value only changes through movements). */
CREATE OR ALTER PROCEDURE dbo.usp_Dashboard_Summary
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Now DATETIME2(0) = dbo.fn_Now();
    DECLARE @Today DATE = CAST(@Now AS DATE);
    DECLARE @Start7 DATE = DATEADD(DAY, -6, @Today);
    DECLARE @Start14 DATE = DATEADD(DAY, -13, @Today);

    ;WITH stock AS
    (
        SELECT
            COUNT(*) AS ActiveItems,
            ISNULL(SUM(StockValue), 0) AS StockValue,
            SUM(CASE WHEN StockStatus = 'ok'  THEN 1 ELSE 0 END) AS OkCount,
            SUM(CASE WHEN StockStatus = 'low' THEN 1 ELSE 0 END) AS LowCount,
            SUM(CASE WHEN StockStatus = 'out' THEN 1 ELSE 0 END) AS OutCount,
            SUM(CASE WHEN ExpiringQty > 0 THEN 1 ELSE 0 END) AS ExpiringItems,
            SUM(CASE WHEN ExpiredQty > 0 THEN 1 ELSE 0 END) AS ExpiredItems,
            SUM(CASE WHEN ExpiringQty > 0 OR ExpiredQty > 0 THEN 1 ELSE 0 END) AS ExpiryAlertItems
        FROM dbo.vw_ItemStock
        WHERE IsArchived = 0
    ),
    moves AS
    (
        -- vw_DailyItemMovement already holds the totals per item per day
        SELECT
            SUM(CASE WHEN MovementDay >= @Start7 THEN InValue ELSE 0 END)       AS In7,
            SUM(CASE WHEN MovementDay >= @Start7 THEN OutValue ELSE 0 END)      AS Out7,
            SUM(CASE WHEN MovementDay >= @Start7 THEN UsedValue ELSE 0 END)     AS Used7,
            SUM(CASE WHEN MovementDay <  @Start7 THEN UsedValue ELSE 0 END)     AS UsedPrev7,
            SUM(CASE WHEN MovementDay >= @Start7 THEN PurchaseValue ELSE 0 END) AS Purchases7,
            SUM(CASE WHEN MovementDay <  @Start7 THEN PurchaseValue ELSE 0 END) AS PurchasesPrev7,
            SUM(CASE WHEN MovementDay >= @Start7 THEN WasteValue ELSE 0 END)    AS Waste7,
            SUM(CASE WHEN MovementDay <  @Start7 THEN WasteValue ELSE 0 END)    AS WastePrev7,
            SUM(CASE WHEN MovementDay >= @Today THEN MovementCount ELSE 0 END)  AS TodayMovements,
            SUM(CASE WHEN MovementDay >= @Today THEN InCount ELSE 0 END)        AS TodayIn,
            SUM(CASE WHEN MovementDay >= @Today THEN OutCount ELSE 0 END)       AS TodayOut
        FROM dbo.vw_DailyItemMovement
        WHERE MovementDay >= @Start14
    )
    SELECT
        s.ActiveItems, s.OkCount, s.LowCount, s.OutCount, s.ExpiringItems, s.ExpiredItems, s.ExpiryAlertItems,
        CAST(s.StockValue AS DECIMAL(16, 2)) AS StockValue,
        CAST(s.StockValue - ISNULL(m.In7, 0) + ISNULL(m.Out7, 0) AS DECIMAL(16, 2)) AS StockValue7dAgo,
        CAST(ISNULL(m.Used7, 0) AS DECIMAL(16, 2)) AS Used7d,
        CAST(ISNULL(m.UsedPrev7, 0) AS DECIMAL(16, 2)) AS UsedPrev7d,
        CAST(ISNULL(m.Purchases7, 0) AS DECIMAL(16, 2)) AS Purchases7d,
        CAST(ISNULL(m.PurchasesPrev7, 0) AS DECIMAL(16, 2)) AS PurchasesPrev7d,
        CAST(ISNULL(m.Waste7, 0) AS DECIMAL(16, 2)) AS Waste7d,
        CAST(ISNULL(m.WastePrev7, 0) AS DECIMAL(16, 2)) AS WastePrev7d,
        ISNULL(m.TodayMovements, 0) AS TodayMovements,
        ISNULL(m.TodayIn, 0) AS TodayIn,
        ISNULL(m.TodayOut, 0) AS TodayOut,
        @Now AS GeneratedAt
    FROM stock AS s
    CROSS JOIN moves AS m;
END
GO

/* Daily values for the trend chart, plus the same number of days
   immediately before (for the "compare with previous period" line). */
CREATE OR ALTER PROCEDURE dbo.usp_Dashboard_Trend
    @Days INT = 30
AS
BEGIN
    SET NOCOUNT ON;
    IF @Days IS NULL OR @Days NOT IN (7, 14, 30, 90) SET @Days = 30;

    DECLARE @Today DATE = CAST(dbo.fn_Now() AS DATE);
    DECLARE @Start DATE = DATEADD(DAY, 1 - @Days, @Today);
    DECLARE @PrevStart DATE = DATEADD(DAY, -@Days, @Start);

    ;WITH d10 AS (SELECT v FROM (VALUES (0), (1), (2), (3), (4), (5), (6), (7), (8), (9)) AS t (v)),
    n AS (SELECT a.v + b.v * 10 AS i FROM d10 AS a CROSS JOIN d10 AS b),
    days AS (SELECT i, DATEADD(DAY, i, @Start) AS DayDate, DATEADD(DAY, i, @PrevStart) AS PrevDayDate
             FROM n WHERE i < @Days),
    agg AS
    (
        -- Totals per day for all items together
        SELECT
            MovementDay AS DayDate,
            SUM(UsedValue)     AS UsedValue,
            SUM(PurchaseValue) AS PurchaseValue,
            SUM(WasteValue)    AS WasteValue
        FROM dbo.vw_DailyItemMovement
        WHERE MovementDay >= @PrevStart AND MovementDay <= @Today
        GROUP BY MovementDay
    )
    SELECT
        d.DayDate,
        CAST(ISNULL(c.UsedValue, 0) AS DECIMAL(16, 2))     AS UsedValue,
        CAST(ISNULL(c.PurchaseValue, 0) AS DECIMAL(16, 2)) AS PurchaseValue,
        CAST(ISNULL(c.WasteValue, 0) AS DECIMAL(16, 2))    AS WasteValue,
        d.PrevDayDate,
        CAST(ISNULL(p.UsedValue, 0) AS DECIMAL(16, 2))     AS PrevUsedValue,
        CAST(ISNULL(p.PurchaseValue, 0) AS DECIMAL(16, 2)) AS PrevPurchaseValue,
        CAST(ISNULL(p.WasteValue, 0) AS DECIMAL(16, 2))    AS PrevWasteValue
    FROM days AS d
    LEFT JOIN agg AS c ON c.DayDate = d.DayDate
    LEFT JOIN agg AS p ON p.DayDate = d.PrevDayDate
    ORDER BY d.DayDate;
END
GO

/* Chart data. Result sets: 1 = value by category, 2 = top used items. */
CREATE OR ALTER PROCEDURE dbo.usp_Dashboard_Breakdown
    @Days INT = 30,
    @Top  INT = 6
AS
BEGIN
    SET NOCOUNT ON;
    IF @Days IS NULL OR @Days NOT IN (7, 14, 30, 90) SET @Days = 30;
    IF @Top IS NULL OR @Top < 1 OR @Top > 20 SET @Top = 6;

    SELECT CategoryId, Name, Color, ItemCount, StockValue
    FROM dbo.vw_CategorySummary
    ORDER BY StockValue DESC, Name;

    SELECT TOP (@Top)
        v.ItemId, v.Name, v.Unit, v.CategoryColor,
        u.OutQty, CAST(u.OutValue AS DECIMAL(16, 2)) AS OutValue
    FROM dbo.fn_ItemUsage(@Days) AS u
    JOIN dbo.vw_ItemStock AS v ON v.ItemId = u.ItemId
    ORDER BY u.OutValue DESC, v.Name;
END
GO

/* What needs action now.
   Result sets: 1 = items at/below reorder level with days of cover and a
   suggested order quantity, 2 = batches expired or expiring within 7 days. */
CREATE OR ALTER PROCEDURE dbo.usp_Dashboard_Attention
    @Top INT = 8
AS
BEGIN
    SET NOCOUNT ON;
    IF @Top IS NULL OR @Top < 1 OR @Top > 50 SET @Top = 8;
    DECLARE @Today DATE = CAST(dbo.fn_Now() AS DATE);

    SELECT TOP (@Top)
        v.ItemId, v.Sku, v.Name, v.Unit, v.QuantityOnHand, v.ReorderLevel, v.StockStatus, v.UnitCost,
        v.CategoryColor, v.SupplierId, v.SupplierName,
        CAST(ISNULL(u.AvgDailyUsage, 0) AS DECIMAL(12, 2)) AS AvgDailyUsage,
        CASE WHEN u.AvgDailyUsage > 0 THEN CAST(FLOOR(v.QuantityOnHand / u.AvgDailyUsage) AS INT) END AS DaysOfCover,
        CASE WHEN v.ReorderLevel * 2 > CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) THEN v.ReorderLevel * 2
             ELSE CAST(CEILING(ISNULL(u.AvgDailyUsage, 0) * 14) AS INT) END - v.QuantityOnHand AS SuggestedOrderQty
    FROM dbo.vw_ItemStock AS v
    LEFT JOIN dbo.fn_ItemUsage(30) AS u ON u.ItemId = v.ItemId
    WHERE v.IsArchived = 0 AND v.StockStatus IN ('low', 'out')
    ORDER BY CASE v.StockStatus WHEN 'out' THEN 0 ELSE 1 END,
             CAST(v.QuantityOnHand AS DECIMAL(12, 2)) / NULLIF(v.ReorderLevel, 0),
             v.Name;

    -- vw_BatchStock only holds batches that still have stock
    SELECT TOP (@Top)
        BatchId, ItemId, ItemName, Sku, Unit, QuantityRemaining, ExpirationDate,
        DaysToExpiry AS DaysLeft,
        RemainingValue AS Value
    FROM dbo.vw_BatchStock
    WHERE ItemIsArchived = 0
      AND ExpirationDate IS NOT NULL
      AND ExpirationDate <= DATEADD(DAY, 7, @Today)
    ORDER BY ExpirationDate, ItemName;
END
GO

/* Inventory snapshot for CSV export (all active items). */
CREATE OR ALTER PROCEDURE dbo.usp_Report_Inventory
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        v.Sku, v.Name, v.CategoryName, v.SupplierName, v.Unit, v.QuantityOnHand, v.ReorderLevel,
        v.UnitCost, v.StockValue, v.StockStatus, v.NextExpiry, v.ExpiringQty, v.ExpiredQty,
        CAST(ISNULL(u.AvgDailyUsage, 0) AS DECIMAL(12, 2)) AS AvgDailyUsage30d,
        CASE WHEN u.AvgDailyUsage > 0 THEN CAST(FLOOR(v.QuantityOnHand / u.AvgDailyUsage) AS INT) END AS DaysOfCover,
        v.UpdatedAt
    FROM dbo.vw_ItemStock AS v
    LEFT JOIN dbo.fn_ItemUsage(30) AS u ON u.ItemId = v.ItemId
    WHERE v.IsArchived = 0
    ORDER BY v.CategoryName, v.Name;
END
GO

/* Movement log for CSV export (same filters as usp_Movement_List, max 50,000 rows). */
CREATE OR ALTER PROCEDURE dbo.usp_Report_Movements
    @DateFrom   DATE = NULL,
    @DateTo     DATE = NULL,
    @Type       VARCHAR(3) = NULL,
    @Reason     NVARCHAR(30) = NULL,
    @ItemId     INT = NULL,
    @CategoryId INT = NULL,
    @Search     NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @From DATETIME2(0) = CAST(ISNULL(@DateFrom, '2000-01-01') AS DATETIME2(0));
    DECLARE @To   DATETIME2(0) = DATEADD(DAY, 1, CAST(ISNULL(@DateTo, '9998-12-30') AS DATETIME2(0)));
    DECLARE @Like NVARCHAR(110) = NULL;

    SET @Search = NULLIF(LTRIM(RTRIM(@Search)), N'');
    SET @Type = NULLIF(@Type, '');
    SET @Reason = NULLIF(@Reason, N'');
    IF @Search IS NOT NULL
        SET @Like = N'%' + REPLACE(REPLACE(REPLACE(@Search, N'[', N'[[]'), N'%', N'[%]'), N'_', N'[_]') + N'%';

    SELECT TOP (50000)
        MovementDate, Sku, ItemName, CategoryName, MovementType, Reason,
        Quantity, Unit, UnitCost, TotalCost, QuantityBefore, QuantityAfter,
        ReferenceNo, Notes, UserName
    FROM dbo.vw_MovementDetails
    WHERE MovementDate >= @From AND MovementDate < @To
      AND (@Type IS NULL OR MovementType = @Type)
      AND (@Reason IS NULL OR Reason = @Reason
           OR (@Reason = N'usage' AND Reason IN (N'used', N'sold'))
           OR (@Reason = N'waste' AND Reason IN (N'spoiled', N'expired', N'damaged')))
      AND (@ItemId IS NULL OR ItemId = @ItemId)
      AND (@CategoryId IS NULL OR CategoryId = @CategoryId)
      AND (@Like IS NULL OR ItemName LIKE @Like OR Sku LIKE @Like OR Notes LIKE @Like OR ReferenceNo LIKE @Like)
    ORDER BY MovementDate DESC, MovementId DESC;
END
GO

PRINT 'Stored procedures ready.';
GO
