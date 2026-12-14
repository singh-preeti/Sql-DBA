/*
======================================================================
BEGINNER BANKING DBA PRACTICAL LAB
======================================================================

This simple lab teaches beginner DBA tasks using SQL Server and SSMS.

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
STEP 2: Create the banking database
------------------------------------------------ */

IF DB_ID('BankingDB') IS NULL
BEGIN
    CREATE DATABASE BankingDB;
    PRINT 'BankingDB was created.';
END
ELSE
BEGIN
    PRINT 'BankingDB already exists.';
END;
GO

USE BankingDB;
GO


/* ------------------------------------------------
STEP 3: Set the recovery model

FULL = saves transaction log information for recovery.
SIMPLE = automatically removes old transaction log information.
------------------------------------------------ */

ALTER DATABASE BankingDB
SET RECOVERY FULL;
GO

SELECT
    name,
    recovery_model_desc
FROM sys.databases
WHERE name = 'BankingDB';
GO


/* ------------------------------------------------
STEP 4: Create banking tables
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

IF OBJECT_ID('dbo.Accounts') IS NULL
BEGIN
    CREATE TABLE dbo.Accounts
    (
        AccountID INT IDENTITY(1,1) PRIMARY KEY,
        CustomerID INT NOT NULL,
        AccountNumber CHAR(10) NOT NULL,
        Balance DECIMAL(18,2) NOT NULL,
        CONSTRAINT FK_Accounts_Customers
            FOREIGN KEY (CustomerID)
            REFERENCES dbo.Customers(CustomerID)
    );
END;
GO


/* ------------------------------------------------
STEP 5: Add sample banking records
------------------------------------------------ */

IF NOT EXISTS (SELECT 1 FROM dbo.Customers)
BEGIN
    INSERT dbo.Customers (CustomerName, Email)
    VALUES
        ('Amit Sharma', 'amit@example.com'),
        ('Priya Patel', 'priya@example.com');

    INSERT dbo.Accounts
        (CustomerID, AccountNumber, Balance)
    VALUES
        (1, '1000000001', 50000.00),
        (2, '1000000002', 32000.00);
END;
GO

SELECT *
FROM dbo.Customers;

SELECT *
FROM dbo.Accounts;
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


/* ------------------------------------------------
STEP 7: Take a full backup

The backup folder must exist before you run this step.
------------------------------------------------ */

BACKUP DATABASE BankingDB
TO DISK = 'C:\SQLLab\Backups\BankingDB_Full.bak'
WITH
    NAME = 'BankingDB Full Backup',
    INIT,
    STATS = 10;
GO


/* ------------------------------------------------
STEP 8: Check that the backup is valid
------------------------------------------------ */

RESTORE VERIFYONLY
FROM DISK = 'C:\SQLLab\Backups\BankingDB_Full.bak';
GO


/* ------------------------------------------------
OPTIONAL STEP 9: Restore the database

This creates a second database for practice.
It does not replace the original BankingDB.
------------------------------------------------ */

/*
RESTORE DATABASE BankingDB_Restore
FROM DISK = 'C:\SQLLab\Backups\BankingDB_Full.bak'
WITH REPLACE;
*/


/* ------------------------------------------------
STEP 10: Run a database integrity check
------------------------------------------------ */

DBCC CHECKDB('BankingDB');
GO


/* ------------------------------------------------
STEP 11: Try COMMIT

COMMIT saves the changes.
------------------------------------------------ */

BEGIN TRANSACTION;

UPDATE dbo.Accounts
SET Balance = Balance - 500
WHERE AccountID = 1;

UPDATE dbo.Accounts
SET Balance = Balance + 500
WHERE AccountID = 2;

COMMIT TRANSACTION;
GO

SELECT AccountID, Balance
FROM dbo.Accounts
ORDER BY AccountID;
GO


/* ------------------------------------------------
STEP 12: Try ROLLBACK

ROLLBACK cancels the changes.
------------------------------------------------ */

BEGIN TRANSACTION;

UPDATE dbo.Accounts
SET Balance = Balance - 1000
WHERE AccountID = 1;

-- Check the temporary result.
SELECT AccountID, Balance
FROM dbo.Accounts
WHERE AccountID = 1;

-- Cancel the changes.
ROLLBACK TRANSACTION;
GO

SELECT AccountID, Balance
FROM dbo.Accounts
WHERE AccountID = 1;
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

USE BankingDB;

BEGIN TRANSACTION;

UPDATE dbo.Accounts
SET Balance = Balance - 10
WHERE AccountID = 1;

-- Leave this transaction open.
-- Do not click COMMIT or ROLLBACK yet.
*/

/*
WINDOW 2 - WAITER

USE BankingDB;

UPDATE dbo.Accounts
SET Balance = Balance + 10
WHERE AccountID = 1;

-- This query will wait while Window 1 holds the lock.
*/

/*
WINDOW 3 - INVESTIGATION

USE BankingDB;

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
DEADLOCK PRACTICE
============================================================

Open TWO query windows in SSMS.

Do the steps slowly and in this order.
============================================================ */

/*
WINDOW 1 - STEP 1

USE BankingDB;

BEGIN TRANSACTION;

UPDATE dbo.Accounts
SET Balance = Balance - 1
WHERE AccountID = 1;
*/

/*
WINDOW 2 - STEP 1

USE BankingDB;

BEGIN TRANSACTION;

UPDATE dbo.Accounts
SET Balance = Balance - 1
WHERE AccountID = 2;
*/

/*
WINDOW 1 - STEP 2

UPDATE dbo.Accounts
SET Balance = Balance + 1
WHERE AccountID = 2;

-- This query waits for Account 2.
*/

/*
WINDOW 2 - STEP 2

UPDATE dbo.Accounts
SET Balance = Balance + 1
WHERE AccountID = 1;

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

ALTER DATABASE BankingDB
SET QUERY_STORE = ON;
GO

ALTER DATABASE BankingDB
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
WHERE name = 'BankingDB';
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
2. Is BankingDB ONLINE?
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

PRINT 'Beginner Banking DBA lab completed.';
