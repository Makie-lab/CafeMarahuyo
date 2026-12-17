/* =====================================================================
   Cafe Marahuyo Inventory System
   01_schema.sql — database, tables, constraints and indexes

   Run with sqlcmd (scripting variables are supplied by docker/mssql/init-db.sh):
     sqlcmd -v DB_NAME="CafeMarahuyoInventory" -i 01_schema.sql
   The script is idempotent: it only creates objects that do not exist yet.
   All timestamps are stored in Philippine Standard Time (UTC+8).
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
GO

IF DB_ID(N'$(DB_NAME)') IS NULL
BEGIN
    DECLARE @create NVARCHAR(300) = N'CREATE DATABASE ' + QUOTENAME(N'$(DB_NAME)') + N';';
    EXEC (@create);
    PRINT 'Created database $(DB_NAME)';
END
GO

USE [$(DB_NAME)];
GO

/* Without this, SQL Server can skip ~1000 identity values after an unclean
   restart, which would make the generated SKUs (CM-00024) jump to CM-01024. */
IF EXISTS (SELECT 1 FROM sys.database_scoped_configurations WHERE name = 'IDENTITY_CACHE' AND value = 1)
    ALTER DATABASE SCOPED CONFIGURATION SET IDENTITY_CACHE = OFF;
GO

/* ---------------------------------------------------------------------
   Current local time (Philippines has no daylight saving time).
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_Now()
RETURNS DATETIME2(0)
AS
BEGIN
    RETURN CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00'));
END
GO

/* ---------------------------------------------------------------------
   Users — system accounts and their role
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.Users', N'U') IS NULL
CREATE TABLE dbo.Users
(
    UserId            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Users PRIMARY KEY,
    Username          NVARCHAR(50)  NOT NULL CONSTRAINT UQ_Users_Username UNIQUE,
    FullName          NVARCHAR(100) NOT NULL,
    Role              VARCHAR(20)   NOT NULL CONSTRAINT CK_Users_Role CHECK (Role IN ('admin', 'manager', 'staff')),
    PasswordHash      VARCHAR(255)  NOT NULL,
    IsActive          BIT           NOT NULL CONSTRAINT DF_Users_IsActive DEFAULT (1),
    FailedLoginCount  INT           NOT NULL CONSTRAINT DF_Users_FailedLoginCount DEFAULT (0),
    LockoutUntil      DATETIME2(0)  NULL,
    LastLoginAt       DATETIME2(0)  NULL,
    CreatedAt         DATETIME2(0)  NOT NULL CONSTRAINT DF_Users_CreatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))
);
GO

/* ---------------------------------------------------------------------
   Categories — groups of items (Color is used by dashboard charts)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.Categories', N'U') IS NULL
CREATE TABLE dbo.Categories
(
    CategoryId   INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Categories PRIMARY KEY,
    Name         NVARCHAR(60)  NOT NULL CONSTRAINT UQ_Categories_Name UNIQUE,
    Description  NVARCHAR(255) NULL,
    Color        CHAR(7)       NOT NULL CONSTRAINT DF_Categories_Color DEFAULT ('#71717A'),
    CreatedAt    DATETIME2(0)  NOT NULL CONSTRAINT DF_Categories_CreatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))
);
GO

/* ---------------------------------------------------------------------
   Suppliers — where stock is purchased from
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.Suppliers', N'U') IS NULL
CREATE TABLE dbo.Suppliers
(
    SupplierId     INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Suppliers PRIMARY KEY,
    Name           NVARCHAR(100) NOT NULL CONSTRAINT UQ_Suppliers_Name UNIQUE,
    ContactPerson  NVARCHAR(100) NULL,
    Phone          NVARCHAR(30)  NULL,
    Email          NVARCHAR(100) NULL,
    Address        NVARCHAR(255) NULL,
    IsActive       BIT           NOT NULL CONSTRAINT DF_Suppliers_IsActive DEFAULT (1),
    CreatedAt      DATETIME2(0)  NOT NULL CONSTRAINT DF_Suppliers_CreatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))
);
GO

/* ---------------------------------------------------------------------
   Items — stock-keeping units. QuantityOnHand always equals the sum of
   StockBatches.QuantityRemaining; only the stock procedures change it.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.Items', N'U') IS NULL
CREATE TABLE dbo.Items
(
    ItemId          INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Items PRIMARY KEY,
    Sku             VARCHAR(40)    NOT NULL CONSTRAINT UQ_Items_Sku UNIQUE,
    Name            NVARCHAR(120)  NOT NULL CONSTRAINT UQ_Items_Name UNIQUE,
    CategoryId      INT            NOT NULL CONSTRAINT FK_Items_Categories REFERENCES dbo.Categories (CategoryId),
    SupplierId      INT            NULL     CONSTRAINT FK_Items_Suppliers REFERENCES dbo.Suppliers (SupplierId),
    Unit            NVARCHAR(20)   NOT NULL,
    UnitCost        DECIMAL(12, 2) NOT NULL CONSTRAINT CK_Items_UnitCost CHECK (UnitCost >= 0),
    ReorderLevel    INT            NOT NULL CONSTRAINT DF_Items_ReorderLevel DEFAULT (0) CONSTRAINT CK_Items_ReorderLevel CHECK (ReorderLevel >= 0),
    QuantityOnHand  INT            NOT NULL CONSTRAINT DF_Items_QuantityOnHand DEFAULT (0) CONSTRAINT CK_Items_QuantityOnHand CHECK (QuantityOnHand >= 0),
    Description     NVARCHAR(500)  NULL,
    IsArchived      BIT            NOT NULL CONSTRAINT DF_Items_IsArchived DEFAULT (0),
    CreatedAt       DATETIME2(0)   NOT NULL CONSTRAINT DF_Items_CreatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00'))),
    CreatedBy       INT            NULL     CONSTRAINT FK_Items_CreatedBy REFERENCES dbo.Users (UserId),
    UpdatedAt       DATETIME2(0)   NOT NULL CONSTRAINT DF_Items_UpdatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00'))),
    UpdatedBy       INT            NULL     CONSTRAINT FK_Items_UpdatedBy REFERENCES dbo.Users (UserId)
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Items_CategoryId' AND object_id = OBJECT_ID(N'dbo.Items'))
    CREATE INDEX IX_Items_CategoryId ON dbo.Items (CategoryId);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Items_SupplierId' AND object_id = OBJECT_ID(N'dbo.Items'))
    CREATE INDEX IX_Items_SupplierId ON dbo.Items (SupplierId);
GO

/* ---------------------------------------------------------------------
   StockBatches — one row per delivery (stock in). Stock outs consume
   batches First-Expired-First-Out (FEFO).
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.StockBatches', N'U') IS NULL
CREATE TABLE dbo.StockBatches
(
    BatchId            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_StockBatches PRIMARY KEY,
    ItemId             INT            NOT NULL CONSTRAINT FK_StockBatches_Items REFERENCES dbo.Items (ItemId),
    SupplierId         INT            NULL     CONSTRAINT FK_StockBatches_Suppliers REFERENCES dbo.Suppliers (SupplierId),
    ReferenceNo        NVARCHAR(50)   NULL,
    QuantityReceived   INT            NOT NULL CONSTRAINT CK_StockBatches_Received CHECK (QuantityReceived > 0),
    QuantityRemaining  INT            NOT NULL CONSTRAINT CK_StockBatches_Remaining CHECK (QuantityRemaining >= 0),
    UnitCost           DECIMAL(12, 2) NOT NULL CONSTRAINT CK_StockBatches_UnitCost CHECK (UnitCost >= 0),
    ExpirationDate     DATE           NULL,
    ReceivedAt         DATETIME2(0)   NOT NULL,
    CONSTRAINT CK_StockBatches_RemainingLeReceived CHECK (QuantityRemaining <= QuantityReceived)
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockBatches_Item_Expiry' AND object_id = OBJECT_ID(N'dbo.StockBatches'))
    CREATE INDEX IX_StockBatches_Item_Expiry ON dbo.StockBatches (ItemId, ExpirationDate) INCLUDE (QuantityRemaining, UnitCost, ReceivedAt);
GO

/* ---------------------------------------------------------------------
   StockMovements — audit trail of every stock in / stock out
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.StockMovements', N'U') IS NULL
CREATE TABLE dbo.StockMovements
(
    MovementId      BIGINT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_StockMovements PRIMARY KEY,
    ItemId          INT            NOT NULL CONSTRAINT FK_StockMovements_Items REFERENCES dbo.Items (ItemId),
    BatchId         INT            NULL     CONSTRAINT FK_StockMovements_Batches REFERENCES dbo.StockBatches (BatchId),
    MovementType    VARCHAR(3)     NOT NULL CONSTRAINT CK_StockMovements_Type CHECK (MovementType IN ('IN', 'OUT')),
    Reason          NVARCHAR(30)   NOT NULL,
    Quantity        INT            NOT NULL CONSTRAINT CK_StockMovements_Quantity CHECK (Quantity > 0),
    UnitCost        DECIMAL(12, 2) NOT NULL,
    TotalCost       DECIMAL(16, 2) NOT NULL,
    QuantityBefore  INT            NOT NULL,
    QuantityAfter   INT            NOT NULL,
    ReferenceNo     NVARCHAR(50)   NULL,
    Notes           NVARCHAR(255)  NULL,
    MovementDate    DATETIME2(0)   NOT NULL,
    UserId          INT            NOT NULL CONSTRAINT FK_StockMovements_Users REFERENCES dbo.Users (UserId),
    CreatedAt       DATETIME2(0)   NOT NULL CONSTRAINT DF_StockMovements_CreatedAt DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00')))
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockMovements_Date' AND object_id = OBJECT_ID(N'dbo.StockMovements'))
    CREATE INDEX IX_StockMovements_Date ON dbo.StockMovements (MovementDate) INCLUDE (ItemId, MovementType, Reason, Quantity, TotalCost);
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_StockMovements_Item_Date' AND object_id = OBJECT_ID(N'dbo.StockMovements'))
    CREATE INDEX IX_StockMovements_Item_Date ON dbo.StockMovements (ItemId, MovementDate);
GO

/* ---------------------------------------------------------------------
   StockMovementBatches — which batches a stock out consumed (traceability)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.StockMovementBatches', N'U') IS NULL
CREATE TABLE dbo.StockMovementBatches
(
    MovementId  BIGINT         NOT NULL CONSTRAINT FK_SMB_Movements REFERENCES dbo.StockMovements (MovementId),
    BatchId     INT            NOT NULL CONSTRAINT FK_SMB_Batches REFERENCES dbo.StockBatches (BatchId),
    Quantity    INT            NOT NULL CONSTRAINT CK_SMB_Quantity CHECK (Quantity > 0),
    UnitCost    DECIMAL(12, 2) NOT NULL,
    CONSTRAINT PK_StockMovementBatches PRIMARY KEY (MovementId, BatchId)
);
GO

/* ---------------------------------------------------------------------
   More CHECK and DEFAULT constraints. They are added with ALTER TABLE so
   that a database created before these rules gets them too; each one is
   added only if it does not exist yet. The stored procedures check the
   same rules first and show a clear message. These constraints make sure
   that no other program or script can store data that breaks them.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.CK_Users_Username', N'C') IS NULL
    ALTER TABLE dbo.Users ADD CONSTRAINT CK_Users_Username CHECK (LEN(Username) >= 3);
IF OBJECT_ID(N'dbo.CK_Users_FailedLoginCount', N'C') IS NULL
    ALTER TABLE dbo.Users ADD CONSTRAINT CK_Users_FailedLoginCount CHECK (FailedLoginCount >= 0);

-- A colour is # followed by 6 hexadecimal digits, for example #7C4A2D
IF OBJECT_ID(N'dbo.CK_Categories_Color', N'C') IS NULL
    ALTER TABLE dbo.Categories ADD CONSTRAINT CK_Categories_Color
        CHECK (Color LIKE '#[0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F][0-9A-F]');

IF OBJECT_ID(N'dbo.CK_Suppliers_Email', N'C') IS NULL
    ALTER TABLE dbo.Suppliers ADD CONSTRAINT CK_Suppliers_Email
        CHECK (Email IS NULL OR Email LIKE N'_%@_%._%');

-- SKUs use letters, digits, dots, dashes and underscores only
IF OBJECT_ID(N'dbo.CK_Items_Sku', N'C') IS NULL
    ALTER TABLE dbo.Items ADD CONSTRAINT CK_Items_Sku CHECK (Sku <> '' AND Sku NOT LIKE '%[^A-Z0-9._-]%');
IF OBJECT_ID(N'dbo.CK_Items_Name', N'C') IS NULL
    ALTER TABLE dbo.Items ADD CONSTRAINT CK_Items_Name CHECK (LEN(Name) > 0);
IF OBJECT_ID(N'dbo.CK_Items_Unit', N'C') IS NULL
    ALTER TABLE dbo.Items ADD CONSTRAINT CK_Items_Unit CHECK (LEN(Unit) > 0);

IF OBJECT_ID(N'dbo.DF_StockBatches_ReceivedAt', N'D') IS NULL
    ALTER TABLE dbo.StockBatches ADD CONSTRAINT DF_StockBatches_ReceivedAt
        DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00'))) FOR ReceivedAt;
IF OBJECT_ID(N'dbo.CK_StockBatches_Expiry', N'C') IS NULL
    ALTER TABLE dbo.StockBatches ADD CONSTRAINT CK_StockBatches_Expiry
        CHECK (ExpirationDate IS NULL OR ExpirationDate >= CAST(ReceivedAt AS DATE));

IF OBJECT_ID(N'dbo.DF_StockMovements_MovementDate', N'D') IS NULL
    ALTER TABLE dbo.StockMovements ADD CONSTRAINT DF_StockMovements_MovementDate
        DEFAULT (CONVERT(DATETIME2(0), SWITCHOFFSET(SYSDATETIMEOFFSET(), '+08:00'))) FOR MovementDate;
-- Each movement type has its own list of reasons
IF OBJECT_ID(N'dbo.CK_StockMovements_Reason', N'C') IS NULL
    ALTER TABLE dbo.StockMovements ADD CONSTRAINT CK_StockMovements_Reason
        CHECK ((MovementType = 'IN'  AND Reason IN (N'purchase', N'opening', N'return', N'adjustment'))
            OR (MovementType = 'OUT' AND Reason IN (N'used', N'sold', N'spoiled', N'expired', N'damaged',
                                                    N'adjustment', N'returned')));
-- The quantity after a movement is the quantity before, plus (IN) or minus (OUT) the quantity moved
IF OBJECT_ID(N'dbo.CK_StockMovements_Balance', N'C') IS NULL
    ALTER TABLE dbo.StockMovements ADD CONSTRAINT CK_StockMovements_Balance
        CHECK (QuantityBefore >= 0 AND QuantityAfter >= 0
               AND QuantityAfter = CASE MovementType WHEN 'IN' THEN QuantityBefore + Quantity
                                                     ELSE QuantityBefore - Quantity END);
IF OBJECT_ID(N'dbo.CK_StockMovements_Cost', N'C') IS NULL
    ALTER TABLE dbo.StockMovements ADD CONSTRAINT CK_StockMovements_Cost CHECK (UnitCost >= 0 AND TotalCost >= 0);

IF OBJECT_ID(N'dbo.CK_SMB_UnitCost', N'C') IS NULL
    ALTER TABLE dbo.StockMovementBatches ADD CONSTRAINT CK_SMB_UnitCost CHECK (UnitCost >= 0);
GO

PRINT 'Schema ready.';
GO
