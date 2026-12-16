/*
======================================================================
MODULE 3 - INDEXES FOR MIXED READ AND WRITE WORKLOADS
E-COMMERCE / BEGINNER SSMS LAB
======================================================================

This lab uses the existing EcommerceDB and dbo.Orders table from the
Module2 lab. It does not create a database, drop tables, or change
existing order data.

We will:
  1. Measure a customer order-history query and a small write workload.
  2. Add one candidate index for the read query.
  3. Repeat the same tests and decide whether the read benefit justifies
     the extra write and storage cost.

Run each step in order in SSMS. Ctrl+M includes the actual execution plan.
======================================================================
*/

USE EcommerceDB;
GO

IF OBJECT_ID(N'dbo.Orders', N'U') IS NULL
BEGIN
    RAISERROR(
        'dbo.Orders was not found. Run the Module2 table setup in your training EcommerceDB first.',
        16,
        1
    );
    RETURN;
END;
GO


/* ------------------------------------------------
STEP 1: Inspect the existing Orders indexes

The key columns are used to search, join or sort. Included columns can
cover the output of a query, but cannot provide seek or sort order.
The existing Module2 indexes are the starting point for our test.
------------------------------------------------ */

SELECT
    i.name AS IndexName,
    i.type_desc AS IndexType,
    ic.key_ordinal AS KeyPosition,
    c.name AS ColumnName,
    ic.is_included_column AS IsIncludedColumn
FROM sys.indexes AS i
JOIN sys.index_columns AS ic
    ON i.object_id = ic.object_id
   AND i.index_id = ic.index_id
JOIN sys.columns AS c
    ON ic.object_id = c.object_id
   AND ic.column_id = c.column_id
WHERE i.object_id = OBJECT_ID(N'dbo.Orders')
  AND i.index_id > 0
ORDER BY i.name, ic.is_included_column, ic.key_ordinal, c.name;
GO

/*
Look for PK_Orders (clustered) and IX_Orders_CustomerID (nonclustered).
If IX_Orders_CustomerHistory_Candidate already exists from an earlier run,
the baseline below will include it. For a fresh baseline, remove only that
lab-created index after confirming it is the candidate from this exercise:

DROP INDEX IX_Orders_CustomerHistory_Candidate ON dbo.Orders;
*/


/* ------------------------------------------------
STEP 2: Measure the read workload before the candidate index

Example shop feature: show one customer's orders from a date range,
newest first. This filters by CustomerID and OrderDate, then sorts by
OrderDate. Record the plan and logical reads before changing indexes.
------------------------------------------------ */

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

SELECT
    OrderID,
    OrderDate,
    OrderStatus,
    OrderTotal
FROM dbo.Orders
WHERE CustomerID = 77
  AND OrderDate >= '2024-01-01'
  AND OrderDate <  '2025-01-01'
ORDER BY OrderDate DESC;
GO

/*
In the actual plan, note the access method (Seek or Scan), any Sort or
Key Lookup, and the estimated versus actual rows. In Messages, record
logical reads and CPU/elapsed time. A Seek alone does not prove a query
is faster.
*/


/* ------------------------------------------------
STEP 3: Measure a small write workload before the candidate index

This simulates a checkout inserting orders and then fulfillment updating
their status and total. The transaction is rolled back, so test orders do
not remain in dbo.Orders. SQL Server still performs the index work during
the test. Rollback may leave gaps in the identity values; that is normal.

Repeat this exact batch after adding the index. Compare STATISTICS TIME
and the index-usage counters, not just the execution-plan picture.
------------------------------------------------ */

DECLARE @InsertedOrderIDs TABLE (OrderID INT PRIMARY KEY);

BEGIN TRY
    BEGIN TRANSACTION;

    ;WITH Digits AS
    (
        SELECT n FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) d(n)
    ),
    Numbers AS
    (
        SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
        FROM Digits a
        CROSS JOIN Digits b
        CROSS JOIN Digits c
        CROSS JOIN Digits d
    )
    INSERT dbo.Orders
        (CustomerID, OrderDate, OrderStatus, OrderTotal, OrderNote)
    OUTPUT inserted.OrderID INTO @InsertedOrderIDs (OrderID)
    SELECT
        77,
        DATEADD(DAY, n % 365, CONVERT(DATE, '2024-01-01')),
        'Pending',
        CONVERT(DECIMAL(12,2), 25.00 + (n % 500)),
        N'Module 3 write test ' + CONVERT(NVARCHAR(10), n)
    FROM Numbers
    WHERE n <= 1000;

    UPDATE o
    SET
        OrderStatus = 'Shipped',
        OrderTotal = OrderTotal + 1.00
    FROM dbo.Orders AS o
    JOIN @InsertedOrderIDs AS testRows
        ON o.OrderID = testRows.OrderID;

    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO



-- Step 1: Declare table variable to store inserted OrderIDs

DECLARE @InsertedOrderIDs TABLE
(
    OrderID INT PRIMARY KEY
);

BEGIN TRY

    -- Step 2: Start transaction
    BEGIN TRANSACTION;

    -- Step 3: Generate numbers from 1 to 10000

    ;WITH Digits AS
    (
        SELECT n
        FROM (VALUES
            (0),(1),(2),(3),(4),
            (5),(6),(7),(8),(9)
        ) d(n)
    ),
    Numbers AS
    (
        SELECT
            ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
        FROM Digits a
        CROSS JOIN Digits b
        CROSS JOIN Digits c
        CROSS JOIN Digits d
    )

    -- Step 4: Insert 1000 test orders

    INSERT INTO dbo.Orders
    (
        CustomerID,
        OrderDate,
        OrderStatus,
        OrderTotal,
        OrderNote
    )
    OUTPUT inserted.OrderID
    INTO @InsertedOrderIDs (OrderID)

    SELECT
        77,
        DATEADD(
            DAY,
            n % 365,
            CONVERT(DATE, '2024-01-01')
        ),
        'Pending',
        CONVERT(DECIMAL(12,2), 25.00 + (n % 500)),
        N'Module 3 write test ' + CONVERT(NVARCHAR(10), n)

    FROM Numbers
    WHERE n <= 1000;


    -- Step 5: Display number of inserted records

    SELECT COUNT(*) AS InsertedRecords
    FROM @InsertedOrderIDs;


    -- Step 6: Update the same 1000 records

    UPDATE o
    SET
        OrderStatus = 'Shipped',
        OrderTotal = OrderTotal + 1.00

    FROM dbo.Orders AS o

    INNER JOIN @InsertedOrderIDs AS testRows
        ON o.OrderID = testRows.OrderID;


    -- Step 7: Display number of updated records

    SELECT @@ROWCOUNT AS UpdatedRecords;


    -- Step 8: Rollback all changes

    ROLLBACK TRANSACTION;

    PRINT 'Test completed. All INSERT and UPDATE changes rolled back.';

END TRY

BEGIN CATCH

    -- Step 9: Handle errors

    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;


/*Generate an error during INSERT
Scenario: We attempt to insert 1,000 orders, but deliberately insert NULL into the CustomerID column. 
If CustomerID has a NOT NULL constraint, SQL Server generates an error.*/

-- Step 1: Declare table variable

DECLARE @InsertedOrderIDs TABLE
(
    OrderID INT PRIMARY KEY
);

BEGIN TRY

    -- Step 2: Start transaction
    BEGIN TRANSACTION;

    PRINT 'Transaction Started';

    -- Step 3: Attempt INSERT with deliberate error

    INSERT INTO dbo.Orders
    (
        CustomerID,
        OrderDate,
        OrderStatus,
        OrderTotal,
        OrderNote
    )
    OUTPUT inserted.OrderID
    INTO @InsertedOrderIDs (OrderID)

    VALUES
    (
        NULL,  -- Deliberate error if CustomerID is NOT NULL
        GETDATE(),
        'Pending',
        500.00,
        'Testing error handling'
    );

    PRINT 'Insert Successful';

    -- Step 4: Update records
    UPDATE dbo.Orders
    SET OrderStatus = 'Shipped'
    WHERE OrderID IN
    (
        SELECT OrderID FROM @InsertedOrderIDs
    );

    -- Step 5: Commit if everything succeeds
    COMMIT TRANSACTION;

    PRINT 'Transaction Committed';

END TRY

BEGIN CATCH

    PRINT 'ERROR OCCURRED';

    PRINT ERROR_MESSAGE();

    -- Step 6: Rollback transaction
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;

    PRINT 'Transaction Rolled Back';

END CATCH;
GO




/* ------------------------------------------------
STEP 4: Propose and create one candidate index

Proposal: use CustomerID first because the read query finds one customer.
Use OrderDate second because the query filters and sorts by date.
Include OrderStatus and OrderTotal because they are returned by the query.

This is a candidate, not an automatic recommendation. It overlaps the
existing CustomerID index. The test will tell us whether its extra read
benefit is worth its added storage and write work.
------------------------------------------------ */

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.Orders')
      AND name = N'IX_Orders_CustomerHistory_Candidate'
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_Orders_CustomerHistory_Candidate
    ON dbo.Orders (CustomerID, OrderDate DESC)
    INCLUDE (OrderStatus, OrderTotal);
END;
GO


/* ------------------------------------------------
STEP 5: Repeat the same read test

Run the same query with the actual plan on. Compare its result, plan,
logical reads, CPU and elapsed time against Step 2.
------------------------------------------------ */

SELECT
    OrderID,
    OrderDate,
    OrderStatus,
    OrderTotal
FROM dbo.Orders
WHERE CustomerID = 77
  AND OrderDate >= '2024-01-01'
  AND OrderDate <  '2025-01-01'
ORDER BY OrderDate DESC;
GO


/* ------------------------------------------------
STEP 6: Repeat the same write test after adding the index

Run the exact transaction from Step 3 again. Compare its Messages output
with the first run. Index maintenance can make inserts and updates slower.
The extra index also uses disk space.
------------------------------------------------ */

DECLARE @InsertedOrderIDs TABLE (OrderID INT PRIMARY KEY);

BEGIN TRY
    BEGIN TRANSACTION;

    ;WITH Digits AS
    (
        SELECT n FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) d(n)
    ),
    Numbers AS
    (
        SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
        FROM Digits a
        CROSS JOIN Digits b
        CROSS JOIN Digits c
        CROSS JOIN Digits d
    )
    INSERT dbo.Orders
        (CustomerID, OrderDate, OrderStatus, OrderTotal, OrderNote)
    OUTPUT inserted.OrderID INTO @InsertedOrderIDs (OrderID)
    SELECT
        77,
        DATEADD(DAY, n % 365, CONVERT(DATE, '2024-01-01')),
        'Pending',
        CONVERT(DECIMAL(12,2), 25.00 + (n % 500)),
        N'Module 3 write test ' + CONVERT(NVARCHAR(10), n)
    FROM Numbers
    WHERE n <= 1000;

    UPDATE o
    SET
        OrderStatus = 'Shipped',
        OrderTotal = OrderTotal + 1.00
    FROM dbo.Orders AS o
    JOIN @InsertedOrderIDs AS testRows
        ON o.OrderID = testRows.OrderID;

    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO




/* ------------------------------------------------
STEP 7: Check read use and write maintenance

user_seeks/user_scans show observed reads; user_updates shows index
maintenance activity. These counters reset after some SQL Server events,
so use them over a known test period and compare before/after.
------------------------------------------------ */

SELECT
    i.name AS IndexName,
    COALESCE(us.user_seeks, 0) AS UserSeeks,
    COALESCE(us.user_scans, 0) AS UserScans,
    COALESCE(us.user_lookups, 0) AS UserLookups,
    COALESCE(us.user_updates, 0) AS UserUpdates,
    SUM(ps.used_page_count) * 8 / 1024.0 AS UsedMB
FROM sys.indexes AS i
LEFT JOIN sys.dm_db_index_usage_stats AS us
    ON us.database_id = DB_ID()
   AND us.object_id = i.object_id
   AND us.index_id = i.index_id
LEFT JOIN sys.dm_db_partition_stats AS ps
    ON ps.object_id = i.object_id
   AND ps.index_id = i.index_id
WHERE i.object_id = OBJECT_ID(N'dbo.Orders')
  AND i.index_id > 0
GROUP BY
    i.object_id,
    i.name,
    us.user_seeks,
    us.user_scans,
    us.user_lookups,
    us.user_updates
ORDER BY i.name;
GO

/*
Compare the candidate's reads and UsedMB with its UserUpdates. It is
normal for a useful index to have write cost; decide whether the read
improvement is worth it for your workload.

DMV permission note: some SQL Server versions require VIEW DATABASE STATE
to read these counters.
*/


/* ------------------------------------------------
STEP 8: Use Query Store to check the real workload

Query Store results help decide whether the tested query matters often
enough to justify this index. The Query Store feature was enabled in the
Module2 lab.
------------------------------------------------ */

SELECT actual_state_desc, desired_state_desc
FROM sys.database_query_store_options;
GO

/*
In SSMS Object Explorer:
1. Expand EcommerceDB > Query Store.
2. Open Top Resource Consuming Queries or Regressed Queries.
3. Use a time range that represents normal activity.
4. Compare the query's plans, execution count, duration, CPU and reads.
5. Check whether the candidate index improved an important query without
   slowing other important queries.

Do not keep an index just because it helped one test. Check whether the
workload is mostly reads or writes and whether another index already
provides similar coverage.
*/


/* ------------------------------------------------
STEP 9: Make and record the decision

Keep the candidate only if:
  - It improves a frequent or important read query by a meaningful amount.
  - Results remain correct and the plan's row estimates are reasonable.
  - The write-time increase and extra storage are acceptable.
  - It does not simply duplicate an existing index.

If the benefit is small or the workload is write-heavy, do not add or keep
the candidate. If the read benefit is real, compare the candidate with the
overlapping IX_Orders_CustomerID before deciding whether both are needed.
Only remove an index after checking its full workload usage and owner.
------------------------------------------------ */

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

PRINT 'Module 3 mixed read/write index test completed.';
