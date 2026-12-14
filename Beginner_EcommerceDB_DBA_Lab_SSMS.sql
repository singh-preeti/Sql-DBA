/*
======================================================================
BEGINNER E-COMMERCE DBA PRACTICAL LAB (SSMS)
======================================================================

This lab is the e-commerce version of the beginner BankingDB lab.

It creates a small online-store database with customers, products,
orders, and order items. It demonstrates basic DBA inspection,
backup/recovery, database integrity, transactions, and monitoring.

Before starting:
1. Use a training SQL Server instance, not production.
2. Open this file in SSMS and execute it section by section.
3. Before the backup step, create C:\SQLLab\Backups on the SQL Server
   computer and allow the SQL Server service account to write there.
4. This script creates EcommerceDB if it does not already exist. It does
   not delete the database or existing customer/order data.
======================================================================
*/


/* ------------------------------------------------
STEP 1: Check the SQL Server instance

@@SERVERNAME shows the instance name.
@@VERSION shows SQL Server version and platform details.
------------------------------------------------ */

SELECT
    @@SERVERNAME AS ServerName,
    @@VERSION AS Version;
GO


/* ------------------------------------------------
STEP 2: Check databases on this SQL Server

Look for EcommerceDB and confirm its status and recovery model.
------------------------------------------------ */

SELECT
    name,
    state_desc,
    recovery_model_desc,
    compatibility_level
FROM sys.databases
ORDER BY name;
GO


/* ------------------------------------------------
STEP 3: Create the e-commerce database if needed

DB_ID returns NULL when the named database does not exist.
This makes the script safe to rerun without creating it twice.
------------------------------------------------ */

IF DB_ID(N'EcommerceDB') IS NULL
BEGIN
    CREATE DATABASE EcommerceDB;
    PRINT 'EcommerceDB was created.';
END
ELSE
BEGIN
    PRINT 'EcommerceDB already exists.';
END;
GO

USE EcommerceDB;
GO


/* ------------------------------------------------
STEP 4: Set and check the recovery model

FULL supports transaction-log backups and point-in-time recovery when
regular log backups are also taken.
------------------------------------------------ */

ALTER DATABASE EcommerceDB
SET RECOVERY FULL;
GO

SELECT
    name,
    recovery_model_desc
FROM sys.databases
WHERE name = N'EcommerceDB';
GO


/* ------------------------------------------------
STEP 5: Create the e-commerce tables

Customers stores shopper information.
Products stores items for sale and current stock.
Orders stores each customer purchase.
OrderItems stores the products and quantities in each order.

Primary keys uniquely identify rows. Foreign keys connect related rows.
------------------------------------------------ */

IF OBJECT_ID(N'dbo.Customers', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Customers
    (
        CustomerID INT IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_EcommerceCustomers PRIMARY KEY,
        CustomerName NVARCHAR(100) NOT NULL,
        Email NVARCHAR(200) NOT NULL
            CONSTRAINT UQ_EcommerceCustomers_Email UNIQUE,
        CreatedAt DATETIME2 NOT NULL
            CONSTRAINT DF_EcommerceCustomers_CreatedAt DEFAULT (SYSDATETIME())
    );
END;
GO

IF OBJECT_ID(N'dbo.Products', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Products
    (
        ProductID INT IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_EcommerceProducts PRIMARY KEY,
        SKU VARCHAR(30) NOT NULL
            CONSTRAINT UQ_EcommerceProducts_SKU UNIQUE,
        ProductName NVARCHAR(150) NOT NULL,
        UnitPrice DECIMAL(10,2) NOT NULL,
        StockQuantity INT NOT NULL,
        CONSTRAINT CK_EcommerceProducts_UnitPrice CHECK (UnitPrice >= 0),
        CONSTRAINT CK_EcommerceProducts_Stock CHECK (StockQuantity >= 0)
    );
END;
GO

IF OBJECT_ID(N'dbo.Orders', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Orders
    (
        OrderID INT IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_EcommerceOrders PRIMARY KEY,
        CustomerID INT NOT NULL,
        OrderDate DATETIME2 NOT NULL
            CONSTRAINT DF_EcommerceOrders_OrderDate DEFAULT (SYSDATETIME()),
        OrderStatus VARCHAR(20) NOT NULL
            CONSTRAINT DF_EcommerceOrders_OrderStatus DEFAULT ('Pending'),
        TotalAmount DECIMAL(12,2) NOT NULL
            CONSTRAINT DF_EcommerceOrders_TotalAmount DEFAULT (0),
        CONSTRAINT FK_EcommerceOrders_Customers
            FOREIGN KEY (CustomerID) REFERENCES dbo.Customers(CustomerID),
        CONSTRAINT CK_EcommerceOrders_TotalAmount CHECK (TotalAmount >= 0)
    );
END;
GO

IF OBJECT_ID(N'dbo.OrderItems', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.OrderItems
    (
        OrderItemID INT IDENTITY(1,1) NOT NULL
            CONSTRAINT PK_EcommerceOrderItems PRIMARY KEY,
        OrderID INT NOT NULL,
        ProductID INT NOT NULL,
        Quantity INT NOT NULL,
        UnitPrice DECIMAL(10,2) NOT NULL,
        CONSTRAINT FK_EcommerceOrderItems_Orders
            FOREIGN KEY (OrderID) REFERENCES dbo.Orders(OrderID),
        CONSTRAINT FK_EcommerceOrderItems_Products
            FOREIGN KEY (ProductID) REFERENCES dbo.Products(ProductID),
        CONSTRAINT CK_EcommerceOrderItems_Quantity CHECK (Quantity > 0),
        CONSTRAINT CK_EcommerceOrderItems_UnitPrice CHECK (UnitPrice >= 0)
    );
END;
GO


/* ------------------------------------------------
STEP 6: Add sample customers and products

These IF NOT EXISTS checks prevent duplicate sample rows when the script
is run again.
------------------------------------------------ */

IF NOT EXISTS
(
    SELECT 1
    FROM dbo.Customers
    WHERE Email = N'alex@example.com'
)
    INSERT dbo.Customers (CustomerName, Email)
    VALUES (N'Alex Morgan', N'alex@example.com');

IF NOT EXISTS
(
    SELECT 1
    FROM dbo.Customers
    WHERE Email = N'jamie@example.com'
)
    INSERT dbo.Customers (CustomerName, Email)
    VALUES (N'Jamie Lee', N'jamie@example.com');

IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE SKU = 'SKU-LAPTOP-001')
    INSERT dbo.Products (SKU, ProductName, UnitPrice, StockQuantity)
    VALUES ('SKU-LAPTOP-001', N'Everyday Laptop', 799.99, 25);

IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE SKU = 'SKU-MOUSE-001')
    INSERT dbo.Products (SKU, ProductName, UnitPrice, StockQuantity)
    VALUES ('SKU-MOUSE-001', N'Wireless Mouse', 24.99, 100);

IF NOT EXISTS (SELECT 1 FROM dbo.Products WHERE SKU = 'SKU-BAG-001')
    INSERT dbo.Products (SKU, ProductName, UnitPrice, StockQuantity)
    VALUES ('SKU-BAG-001', N'Laptop Bag', 49.99, 40);
GO

SELECT * FROM dbo.Customers;
SELECT * FROM dbo.Products;
GO


/* ------------------------------------------------
STEP 7: Check database files

Shows the logical names, file types, physical paths, and sizes of the
current database files.
------------------------------------------------ */

SELECT
    name AS FileName,
    type_desc AS FileType,
    physical_name AS FileLocation,
    size * 8 / 1024 AS SizeMB
FROM sys.database_files;
GO


/* ------------------------------------------------
STEP 8: Back up EcommerceDB

The folder must exist on the SQL Server computer, and the SQL Server
service account must have write permission to it.
------------------------------------------------ */

BACKUP DATABASE EcommerceDB
TO DISK = N'C:\SQLLab\Backups\EcommerceDB_Full.bak'
WITH
    NAME = N'EcommerceDB Full Backup',
    INIT,
    STATS = 10;
GO


/* ------------------------------------------------
STEP 9: Verify the backup file

VERIFYONLY checks that SQL Server can read the backup set.
It does not replace a full restore test.
------------------------------------------------ */

RESTORE VERIFYONLY
FROM DISK = N'C:\SQLLab\Backups\EcommerceDB_Full.bak';
GO


/* ------------------------------------------------
OPTIONAL STEP: Restore a training copy

Uncomment the block to restore the backup under a separate database name.
This does not replace EcommerceDB. The destination folder must exist and
the SQL Server service account must be able to write to it.
------------------------------------------------ */

/*
RESTORE DATABASE EcommerceDB_Restore
FROM DISK = N'C:\SQLLab\Backups\EcommerceDB_Full.bak'
WITH
    MOVE N'EcommerceDB' TO N'C:\SQLLab\Backups\EcommerceDB_Restore.mdf',
    MOVE N'EcommerceDB_log' TO N'C:\SQLLab\Backups\EcommerceDB_Restore_log.ldf',
    REPLACE,
    STATS = 10;
*/


/* ------------------------------------------------
STEP 10: Check database integrity

DBCC CHECKDB checks the database for structural and consistency errors.
------------------------------------------------ */

DBCC CHECKDB(N'EcommerceDB');
GO


/* ------------------------------------------------
STEP 11: Place a sample order using a transaction

The transaction:
1. Selects a sample customer and product.
2. Checks and reduces stock.
3. Creates an order and order item.
4. Commits all changes together.

If a step fails, the CATCH block rolls back the transaction so the
database is not left with a partial order.
------------------------------------------------ */

DECLARE @CustomerID INT;
DECLARE @ProductID INT;
DECLARE @Quantity INT = 2;
DECLARE @UnitPrice DECIMAL(10,2);
DECLARE @StockQuantity INT;
DECLARE @OrderID INT;

SELECT TOP (1) @CustomerID = CustomerID
FROM dbo.Customers
WHERE Email = N'alex@example.com';

SELECT TOP (1)
    @ProductID = ProductID,
    @UnitPrice = UnitPrice,
    @StockQuantity = StockQuantity
FROM dbo.Products
WHERE SKU = 'SKU-LAPTOP-001';

IF @CustomerID IS NULL OR @ProductID IS NULL
BEGIN
    THROW 50001, 'Sample customer or product is missing.', 1;
END;

IF @StockQuantity < @Quantity
BEGIN
    THROW 50002, 'Not enough stock to place the sample order.', 1;
END;

BEGIN TRY
    BEGIN TRANSACTION;

    UPDATE dbo.Products
    SET StockQuantity = StockQuantity - @Quantity
    WHERE ProductID = @ProductID
      AND StockQuantity >= @Quantity;

    IF @@ROWCOUNT = 0
    BEGIN
        THROW 50003, 'Stock changed; the order was not placed.', 1;
    END;

    INSERT dbo.Orders (CustomerID, OrderStatus, TotalAmount)
    VALUES
        (@CustomerID, 'Paid', @UnitPrice * @Quantity);

    SET @OrderID = CONVERT(INT, SCOPE_IDENTITY());

    INSERT dbo.OrderItems (OrderID, ProductID, Quantity, UnitPrice)
    VALUES (@OrderID, @ProductID, @Quantity, @UnitPrice);

    COMMIT TRANSACTION;
    PRINT 'Sample order committed successfully.';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
GO

SELECT
    o.OrderID,
    c.CustomerName,
    p.ProductName,
    oi.Quantity,
    oi.UnitPrice,
    o.TotalAmount,
    o.OrderStatus
FROM dbo.Orders o
JOIN dbo.Customers c ON c.CustomerID = o.CustomerID
JOIN dbo.OrderItems oi ON oi.OrderID = o.OrderID
JOIN dbo.Products p ON p.ProductID = oi.ProductID
ORDER BY o.OrderID DESC;
GO

SELECT ProductID, ProductName, StockQuantity
FROM dbo.Products
WHERE SKU = 'SKU-LAPTOP-001';
GO


/* ------------------------------------------------
STEP 12: Demonstrate ROLLBACK

This temporarily reduces product stock. The first SELECT shows the
temporary value. ROLLBACK cancels the update; the last SELECT shows the
original value again.
------------------------------------------------ */

DECLARE @DemoProductID INT;

SELECT @DemoProductID = ProductID
FROM dbo.Products
WHERE SKU = 'SKU-MOUSE-001';

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = @DemoProductID;

SELECT ProductID, ProductName, StockQuantity AS TemporaryStock
FROM dbo.Products
WHERE ProductID = @DemoProductID;

ROLLBACK TRANSACTION;
GO

SELECT ProductID, ProductName, StockQuantity AS StockAfterRollback
FROM dbo.Products
WHERE SKU = 'SKU-MOUSE-001';
GO


/* ------------------------------------------------
STEP 13: Review current wait statistics

Wait statistics are cumulative since SQL Server started. Treat them as
clues and compare changes over time rather than diagnosing from one total.
------------------------------------------------ */

SELECT TOP (10)
    wait_type,
    waiting_tasks_count,
    wait_time_ms
FROM sys.dm_os_wait_stats
WHERE wait_type NOT LIKE 'SLEEP%'
ORDER BY wait_time_ms DESC;
GO


/* ------------------------------------------------
STEP 14: Check currently active requests

Shows currently running requests, their waits, and whether another
session is blocking them.
------------------------------------------------ */

SELECT
    session_id,
    status,
    command,
    cpu_time,
    total_elapsed_time,
    wait_type,
    blocking_session_id
FROM sys.dm_exec_requests
WHERE session_id <> @@SPID;
GO


/* ------------------------------------------------
STEP 15: Enable Query Store

Query Store keeps query and plan history to help investigate performance
changes over time.
------------------------------------------------ */

ALTER DATABASE EcommerceDB
SET QUERY_STORE = ON;
GO

ALTER DATABASE EcommerceDB
SET QUERY_STORE
(
    OPERATION_MODE = READ_WRITE,
    QUERY_CAPTURE_MODE = AUTO
);
GO


/* ------------------------------------------------
STEP 16: Basic e-commerce database health check
------------------------------------------------ */

SELECT
    name AS DatabaseName,
    state_desc AS DatabaseStatus,
    recovery_model_desc AS RecoveryModel,
    compatibility_level AS CompatibilityLevel
FROM sys.databases
WHERE name = N'EcommerceDB';
GO

SELECT
    session_id,
    blocking_session_id,
    wait_type,
    wait_time,
    command
FROM sys.dm_exec_requests
WHERE blocking_session_id <> 0;
GO

SELECT TOP (10)
    wait_type,
    wait_time_ms
FROM sys.dm_os_wait_stats
WHERE wait_type NOT LIKE 'SLEEP%'
ORDER BY wait_time_ms DESC;
GO

SELECT
    p.SKU,
    p.ProductName,
    p.StockQuantity
FROM dbo.Products p
ORDER BY p.ProductName;
GO

PRINT 'Beginner EcommerceDB DBA lab completed.';
