/*
======================================================================
BEGINNER E-COMMERCE DBA PRACTICAL LAB
======================================================================

This simple lab teaches beginner DBA tasks using SQL Server and SSMS.
It follows the same steps as the Banking DBA Practical Lab, using
customers and products for the examples.

Before starting:
1. Open SQL Server Management Studio.
2. Connect to a training SQL Server instance.
3. Create the folder C:\SQLLab\Backups on the SQL Server computer.
4. Execute this file section by section.

Before running the backup section:
- Create C:\SQLLab\Backups on the SQL Server computer.
- Grant the SQL Server service account Modify permission on C:\SQLLab\Backups.
- The SQL Server service in this training environment is MSSQLSERVER.

Do not run this lab on a production database.
======================================================================
*/

/* ------------------------------------------------
STEP 1: Check the SQL Server instance
------------------------------------------------ */

SELECT
    @@SERVERNAME AS ServerName,
    @@VERSION AS SQLServerVersion;
GO

SELECT
    name,
    state_desc,
    recovery_model_desc
FROM sys.databases;
GO


/* ------------------------------------------------
STEP 2: Create the e-commerce database
------------------------------------------------ */

IF DB_ID('EcommerceDB') IS NULL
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
STEP 3: Set the recovery model

FULL = saves transaction log information for recovery.
SIMPLE = automatically removes old transaction log information.
------------------------------------------------ */

ALTER DATABASE EcommerceDB
SET RECOVERY FULL;
GO

SELECT
    name,
    recovery_model_desc
FROM sys.databases
WHERE name = 'EcommerceDB';
GO


/* ------------------------------------------------
STEP 4: Create e-commerce tables
------------------------------------------------ */

IF OBJECT_ID('dbo.Customers') IS NULL
BEGIN
    CREATE TABLE dbo.Customers
    (
        CustomerID INT IDENTITY(1,1) PRIMARY KEY,
        CustomerName NVARCHAR(100) NOT NULL,
        Email NVARCHAR(100) NULL
    );
END;
GO

IF OBJECT_ID('dbo.Products') IS NULL
BEGIN
    CREATE TABLE dbo.Products
    (
        ProductID INT IDENTITY(1,1) PRIMARY KEY,
        ProductName NVARCHAR(100) NOT NULL,
        Price DECIMAL(18,2) NOT NULL,
        StockQuantity INT NOT NULL
    );
END;
GO


/* ------------------------------------------------
STEP 5: Add sample e-commerce records
------------------------------------------------ */

IF NOT EXISTS (SELECT 1 FROM dbo.Customers)
BEGIN
    INSERT dbo.Customers (CustomerName, Email)
    VALUES
        ('Alex Morgan', 'alex@example.com'),
        ('Jamie Lee', 'jamie@example.com');

    INSERT dbo.Products (ProductName, Price, StockQuantity)
    VALUES
        ('Laptop', 799.99, 25),
        ('Wireless Mouse', 24.99, 100);
END;
GO

SELECT *
FROM dbo.Customers;

SELECT *
FROM dbo.Products;
GO


/* ------------------------------------------------
STEP 6: Inspect database files
------------------------------------------------ */

SELECT
    name AS FileName,
    type_desc AS FileType,
    physical_name AS FileLocation,
    size * 8 / 1024 AS SizeMB
FROM sys.database_files;
GO

/* after execution onluy .mdf and .ldf file is shown so to create secondary (.ndf) file you can use beloow command */

    ALTER DATABASE EcommerceDB
ADD FILE(
    NAME = EcommerceDB_Secondary,
    FILENAME = 'C:\Program Files\Microsoft SQL Server\MSSQL16.MSSQLSERVER\MSSQL\DATA\EcommerceDB.ndf',
    SIZE = 8MB,
    MAXSIZE = 100MB,
    FILEGROWTH = 5MB
    );

/* ------------------------------------------------
STEP 7: Take a full backup

The backup folder must exist before you run this step.
------------------------------------------------ */

BACKUP DATABASE EcommerceDB
TO DISK = 'C:\SQLLab\Backups\EcommerceDB_Full.bak'
WITH
    NAME = 'EcommerceDB Full Backup',
    INIT,
    STATS = 10;
GO


/* ------------------------------------------------
STEP 8: Check that the backup is valid
------------------------------------------------ */

RESTORE VERIFYONLY
FROM DISK = 'C:\SQLLab\Backups\EcommerceDB_Full.bak';
GO


/* ------------------------------------------------
OPTIONAL STEP 9: Restore the database

This creates a second database for practice.
It does not replace the original EcommerceDB.
------------------------------------------------ */

/*
RESTORE DATABASE EcommerceDB_Restore
FROM DISK = 'C:\SQLLab\Backups\EcommerceDB_Full.bak'
WITH REPLACE;
*/


/* ------------------------------------------------
STEP 10: Run a database integrity check
------------------------------------------------ */

DBCC CHECKDB('EcommerceDB');
GO


/* ------------------------------------------------
STEP 11: Try COMMIT

This simulates a purchase of one laptop and one mouse.
COMMIT saves both stock changes.
------------------------------------------------ */

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 2;

COMMIT TRANSACTION;
GO

SELECT ProductID, ProductName, StockQuantity
FROM dbo.Products
ORDER BY ProductID;
GO


/* ------------------------------------------------
STEP 12: Try ROLLBACK

ROLLBACK cancels the stock change.
------------------------------------------------ */

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1;

-- Check the temporary result.
SELECT ProductID, ProductName, StockQuantity
FROM dbo.Products
WHERE ProductID = 1;

-- Cancel the change.
ROLLBACK TRANSACTION;
GO

SELECT ProductID, ProductName, StockQuantity
FROM dbo.Products
WHERE ProductID = 1;
GO


/* ============================================================
BLOCKING PRACTICE
============================================================

Open THREE query windows in SSMS.

Window 1: holder
Window 2: waiter
Window 3: investigation
============================================================ */

/*
WINDOW 1 - HOLDER

USE EcommerceDB;

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1;

-- Leave this transaction open.
-- Do not click COMMIT or ROLLBACK yet.
*/

/*
WINDOW 2 - WAITER

USE EcommerceDB;

UPDATE dbo.Products
SET StockQuantity = StockQuantity + 1
WHERE ProductID = 1;

-- This query will wait while Window 1 holds the lock.
*/

/*
WINDOW 3 - INVESTIGATION

USE EcommerceDB;

SELECT
    session_id,
    blocking_session_id,
    wait_type,
    wait_time,
    command
FROM sys.dm_exec_requests
WHERE blocking_session_id <> 0;

-- After finding the blocking session:
-- Return to Window 1 and run ROLLBACK TRANSACTION;
*/


    /* ============================================================
ALTERNATIVE E-COMMERCE BLOCKING PRACTICE: TWO CHECKOUTS
============================================================

Two customers try to buy the same product at nearly the same time.
Window 1 reserves one item but keeps its transaction open. Window 2
tries to reserve the same product and must wait for the row lock.

Use ProductID = 1 and make sure its StockQuantity is greater than zero.
Open THREE query windows.
============================================================ */

/*
WINDOW 1 - FIRST CHECKOUT

USE EcommerceDB;

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1
  AND StockQuantity > 0;

IF @@ROWCOUNT = 0
    PRINT 'No stock available for the first checkout.';
ELSE
    PRINT 'First checkout reserved one item; transaction is still open.';

-- Leave the transaction open so it keeps the product row locked.
*/

/*
WINDOW 2 - SECOND CHECKOUT

USE EcommerceDB;

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1
  AND StockQuantity > 0;

IF @@ROWCOUNT = 0
    PRINT 'No stock available for the second checkout.';
ELSE
    PRINT 'Second checkout reserved one item.';

SELECT ProductID, ProductName, StockQuantity
FROM dbo.Products
WHERE ProductID = 1;

-- This update waits while Window 1 holds the lock.
-- After Window 1 rolls back, this transaction continues.
-- Run ROLLBACK TRANSACTION in Window 2 to restore the sample stock.
*/

/*
WINDOW 3 - FIND THE BLOCKING SESSION

USE EcommerceDB;

SELECT
    session_id,
    blocking_session_id,
    wait_type,
    wait_time,
    command
FROM sys.dm_exec_requests
WHERE blocking_session_id <> 0;
*/

/*
EXERCISE ORDER
1. Run the Window 1 code and leave its transaction open.
2. Run the Window 2 code; its UPDATE should wait.
3. Run the Window 3 query to identify the blocker.
4. In Window 1, run: ROLLBACK TRANSACTION;
5. Window 2 should continue. Review its result.
6. In Window 2, run: ROLLBACK TRANSACTION;

Both rollbacks leave the product stock unchanged after the exercise.
*/


/* ============================================================
DEADLOCK PRACTICE
============================================================

Open TWO query windows in SSMS.

Do the steps slowly and in this order.
============================================================ */

/*
WINDOW 1 - STEP 1

USE EcommerceDB;

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 1;
*/

/*
WINDOW 2 - STEP 1

USE EcommerceDB;

BEGIN TRANSACTION;

UPDATE dbo.Products
SET StockQuantity = StockQuantity - 1
WHERE ProductID = 2;
*/

/*
WINDOW 1 - STEP 2

UPDATE dbo.Products
SET StockQuantity = StockQuantity + 1
WHERE ProductID = 2;

-- This query waits for Product 2.
*/

/*
WINDOW 2 - STEP 2

UPDATE dbo.Products
SET StockQuantity = StockQuantity + 1
WHERE ProductID = 1;

-- SQL Server should detect a deadlock.

-- In the window that still has a transaction:
-- COMMIT TRANSACTION;

-- In the victim window:
-- ROLLBACK TRANSACTION;
*/


/* ------------------------------------------------
STEP 13: View deadlock information

In SSMS Object Explorer:
1. Expand Management.
2. Expand Extended Events.
3. Expand Sessions.
4. Open system_health.
5. Search for xml_deadlock_report.
6. Open the deadlock graph.
------------------------------------------------ */


/* ------------------------------------------------
STEP 14: Capture current wait statistics
------------------------------------------------ */

SELECT TOP 10
    wait_type,
    waiting_tasks_count,
    wait_time_ms
FROM sys.dm_os_wait_stats
WHERE wait_type NOT LIKE 'SLEEP%'
ORDER BY wait_time_ms DESC;
GO


/* ------------------------------------------------
STEP 15: Check active queries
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
STEP 16: Enable Query Store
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
STEP 17: PerfMon

Press Windows + R.
Type perfmon and press Enter.

Open Performance Monitor and add:
- Processor: % Processor Time
- Memory: Available MBytes
- PhysicalDisk: Avg. Disk sec/Read
- PhysicalDisk: Avg. Disk sec/Write
- SQL Server: Batch Requests/sec
------------------------------------------------ */


/* ------------------------------------------------
STEP 18: Simple beginner health check
------------------------------------------------ */

SELECT
    name AS DatabaseName,
    state_desc AS DatabaseStatus,
    recovery_model_desc AS RecoveryModel
FROM sys.databases
WHERE name = 'EcommerceDB';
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

SELECT
    wait_type,
    wait_time_ms
FROM sys.dm_os_wait_stats
WHERE wait_type NOT LIKE 'SLEEP%'
ORDER BY wait_time_ms DESC;
GO


/* ============================================================
LAB REPORT

Write your answers in a separate document:

1. What is the SQL Server name and version?
2. Is EcommerceDB ONLINE?
3. What recovery model is configured?
4. Did the full backup complete successfully?
5. Did RESTORE VERIFYONLY succeed?
6. Did DBCC CHECKDB show any error?
7. What happened during the COMMIT example?
8. What happened during the ROLLBACK example?
9. Which session was blocking the other session?
10. How was the deadlock cycle identified?
11. Which wait type was highest?
12. What operational risk was found?
13. What action would you take first?
============================================================ */

PRINT 'Beginner E-commerce DBA lab completed.';
