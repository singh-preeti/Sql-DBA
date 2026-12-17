/*
================================================================================
SQL SERVER PERFORMANCE INCIDENT INVESTIGATION LAB
Title   : SQL Server Performance Incident Investigation and Optimization
Audience : SQL Server Database Administration and Performance Engineering
Tool    : SQL Server Management Studio (SSMS)

BUSINESS INCIDENT
-----------------
The e-commerce management dashboard is taking too long to display orders for
a selected business date. Users report that the daily order report is slow.

SIMULATED LEADING CAUSE TO INVESTIGATE
--------------------------------------
The report filters with CONVERT(date, OrderDate). Applying a function to the
indexed/search column makes the predicate non-SARGable. In addition, the
Orders table initially has no supporting index for the report's date filter.

You will prove the cause using:
- Baseline duration, CPU and logical reads (STATISTICS TIME / IO)
- Actual execution plan
- Query and index DMVs
- A controlled test: rewrite predicate first, then add a suitable index
- Before/after measurements

IMPORTANT
---------
1. Execute each numbered section sequentially in SSMS.
2. Enable Actual Execution Plan with Ctrl+M before running the report query.
3. Keep the Messages tab open for STATISTICS IO and TIME.
4. Timings and plan choices vary by SQL Server version, hardware and cache.
5. This is a lab database. It does not change production databases.
6. The script creates PerformanceIncidentLab if it does not exist. The setup
   section drops and recreates only the lab's dbo.Orders table.

================================================================================
SECTION 0 - CREATE AND SELECT THE LAB DATABASE
================================================================================
*/
USE master;
GO

IF DB_ID(N'PerformanceIncidentLab') IS NULL
    CREATE DATABASE PerformanceIncidentLab;
GO

USE PerformanceIncidentLab;
GO

/*
================================================================================
SECTION 1 - PREPARE THE INCIDENT DATA
================================================================================
*/
IF OBJECT_ID(N'dbo.Orders', N'U') IS NOT NULL
    DROP TABLE dbo.Orders;
GO

CREATE TABLE dbo.Orders
(
    OrderID       BIGINT IDENTITY(1,1) NOT NULL,
    CustomerID    INT NOT NULL,
    OrderDate     DATETIME2(0) NOT NULL,
    OrderStatus   VARCHAR(20) NOT NULL,
    TotalAmount   DECIMAL(12,2) NOT NULL,
    SalesRegion   VARCHAR(20) NOT NULL,
    CONSTRAINT PK_Orders PRIMARY KEY CLUSTERED (OrderID)
);
GO

/*
Generate 300,000 orders across 365 days.
The selected incident date below will contain a relatively small portion
of the table, making it useful for demonstrating a selective date search.
*/
;WITH N AS
(
    SELECT TOP (300000)
        ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects AS a
    CROSS JOIN sys.all_objects AS b
    CROSS JOIN sys.all_objects AS c
)
INSERT INTO dbo.Orders
(
    CustomerID, OrderDate, OrderStatus, TotalAmount, SalesRegion
)
SELECT
    CONVERT(INT, ((n * 17) % 20000) + 1),
    DATEADD
    (
        SECOND,
        CONVERT(INT, (n * 7919) % 86400),
        DATEADD
        (
            DAY,
            -CONVERT(INT, (n - 1) % 365),
            CONVERT(DATETIME2(0), '2025-01-01')
        )
    ),
    CASE n % 4
        WHEN 0 THEN 'Pending'
        WHEN 1 THEN 'Shipped'
        WHEN 2 THEN 'Delivered'
        ELSE 'Cancelled'
    END,
    CONVERT(DECIMAL(12,2), 50 + ((n * 29) % 200000) / 100.0),
    CASE n % 4
        WHEN 0 THEN 'West'
        WHEN 1 THEN 'South'
        WHEN 2 THEN 'North'
        ELSE 'East'
    END
FROM N;
GO

-- Confirm the data volume and date range.
SELECT
    COUNT_BIG(*) AS TotalOrders,
    MIN(OrderDate) AS EarliestOrderDate,
    MAX(OrderDate) AS LatestOrderDate
FROM dbo.Orders;
GO

-- Check the distribution for the incident date.
DECLARE @IncidentDate DATE = '2025-06-15';

SELECT
    COUNT_BIG(*) AS OrdersOnIncidentDate,
    SUM(TotalAmount) AS TotalSales
FROM dbo.Orders
WHERE CONVERT(DATE, OrderDate) = @IncidentDate;
GO

/*
ENVIRONMENT NOTE:
The incident date is fixed to make the investigation repeatable.
The table initially has only its clustered primary-key index.
*/

 /*
================================================================================
SECTION 2 - SIMULATE THE USER-REPORTED INCIDENT (BASELINE)
================================================================================
Business request:
"Show all orders placed on 15 June 2025."

This is the application's original query. Notice the CONVERT function on
OrderDate. Capture its actual execution plan and STATISTICS output.
*/
DECLARE @IncidentDate DATE = '2025-06-15';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

DECLARE @IncidentDate1 DATE = '2025-06-15';

SELECT
    OrderID,
    CustomerID,
    OrderDate,
    OrderStatus,
    TotalAmount,
    SalesRegion
FROM dbo.Orders
WHERE CONVERT(DATE, OrderDate) = @IncidentDate1
ORDER BY OrderDate;
GO

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
RECORD BASELINE EVIDENCE:
- Execution time (elapsed time)
- CPU time
- Logical reads for dbo.Orders
- Actual execution plan access operator
- Actual rows returned

Expected observation:
A scan is likely because the table has no date index. The CONVERT predicate
also makes the search non-SARGable. Confirm using your actual plan; do not
assume an operator without checking.
*/

 /*
================================================================================
SECTION 3 - INVESTIGATE THE INCIDENT
================================================================================
3A. Inspect the table's indexes. At this point, only the clustered primary key
should exist.
*/
SELECT
    i.name AS IndexName,
    i.type_desc AS IndexType,
    i.is_primary_key
FROM sys.indexes AS i
WHERE i.object_id = OBJECT_ID(N'dbo.Orders');
GO

/*
3B. Check cached query statistics.
Run the baseline query first so it has an opportunity to appear in the cache.
This DMV is cache-based and may not show every query in every circumstance.
*/
SELECT TOP (20)
    qs.execution_count,
    qs.total_worker_time / 1000.0 AS TotalCPU_ms,
    qs.total_elapsed_time / 1000.0 AS TotalElapsed_ms,
    qs.total_logical_reads AS TotalLogicalReads,
    qs.last_execution_time,
    SUBSTRING
    (
        st.text,
        (qs.statement_start_offset / 2) + 1,
        (
            (
                CASE qs.statement_end_offset
                    WHEN -1 THEN DATALENGTH(st.text)
                    ELSE qs.statement_end_offset
                END - qs.statement_start_offset
            ) / 2
        ) + 1
    ) AS QueryText
FROM sys.dm_exec_query_stats AS qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
WHERE st.dbid = DB_ID()
ORDER BY qs.total_logical_reads DESC;
GO

/*
3C. Check currently executing requests.
A query that has already completed will not appear in this result.
*/
SELECT
    session_id,
    status,
    command,
    cpu_time,
    total_elapsed_time,
    logical_reads,
    reads,
    writes,
    wait_type,
    blocking_session_id
FROM sys.dm_exec_requests
WHERE session_id <> @@SPID;
GO

/*
3D. Check database file I/O counters.
These are cumulative since SQL Server started or the counters were reset.
They are supporting context, not proof that this particular query caused
a storage bottleneck.
*/
SELECT
    DB_NAME(vfs.database_id) AS DatabaseName,
    mf.name AS LogicalFileName,
    vfs.num_of_reads,
    vfs.io_stall_read_ms,
    vfs.num_of_writes,
    vfs.io_stall_write_ms,
    vfs.io_stall_read_ms / NULLIF(vfs.num_of_reads, 0) AS AvgReadLatency_ms,
    vfs.io_stall_write_ms / NULLIF(vfs.num_of_writes, 0) AS AvgWriteLatency_ms
FROM sys.dm_io_virtual_file_stats(DB_ID(), NULL) AS vfs
JOIN sys.database_files AS mf
    ON mf.file_id = vfs.file_id;
GO

/*
3E. Check top instance-level waits.
Wait statistics are cumulative and instance-wide. Do not conclude that the
largest historical wait is the cause of this one report's delay.
*/
SELECT TOP (15)
    wait_type,
    waiting_tasks_count,
    wait_time_ms,
    signal_wait_time_ms
FROM sys.dm_os_wait_stats
WHERE wait_type NOT LIKE '%SLEEP%'
  AND waiting_tasks_count > 0
ORDER BY wait_time_ms DESC;
GO

/*
INVESTIGATION CHECKPOINTS:
1. Does dbo.Orders have an index beginning with OrderDate?
2. Does the query apply a function to the OrderDate column?
3. Does the actual plan show a scan?
4. Are logical reads high relative to the number of rows returned?
5. Do the available measurements point to a query-access problem, or do
   they prove a server-wide CPU, memory or disk bottleneck?

Likely finding to validate:
The report reads far more rows/pages than it needs because it cannot perform
a targeted date seek with the current predicate and index design.
*/

 /*
================================================================================
SECTION 4 - CONTROLLED TEST 1: REWRITE THE PREDICATE ONLY
================================================================================
Do not create an index yet. First remove the function from the column.

Non-SARGable:
    WHERE CONVERT(DATE, OrderDate) = @IncidentDate

SARGable range:
    WHERE OrderDate >= @IncidentDate
      AND OrderDate < DATEADD(DAY, 1, @IncidentDate)

This range includes every time on the selected date without applying a
function to the OrderDate column.
*/
DECLARE @IncidentDate2 DATE = '2025-06-15';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

DECLARE @IncidentDate3 DATE = '2025-06-15';

SELECT
    OrderID,
    CustomerID,
    OrderDate,
    OrderStatus,
    TotalAmount,
    SalesRegion
FROM dbo.Orders
WHERE OrderDate >= @IncidentDate3
  AND OrderDate < DATEADD(DAY, 1, @IncidentDate3)
ORDER BY OrderDate;
GO

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
Compare Test 1 with baseline.
There is still no supporting OrderDate index, so SQL Server may still scan.
The rewrite makes the predicate SARGable, but a useful index is also needed
for an efficient seek on this table.
*/

 /*
================================================================================
SECTION 5 - CONTROLLED TEST 2: CREATE A SUPPORTING INDEX
================================================================================
The query filters by OrderDate, returns other columns and sorts by OrderDate.

Create an index on OrderDate and include the returned non-key columns.
OrderID is the clustered key, so SQL Server carries it in the nonclustered
index leaf level automatically.
*/
CREATE NONCLUSTERED INDEX IX_Orders_OrderDate
ON dbo.Orders (OrderDate)
INCLUDE (CustomerID, OrderStatus, TotalAmount, SalesRegion);
GO

-- Confirm the index definition.
EXEC sys.sp_helpindex N'dbo.Orders';
GO

 /*
================================================================================
SECTION 6 - RUN THE TUNED QUERY AND CAPTURE AFTER-MEASUREMENTS
================================================================================
Use the SARGable date range and the supporting index.
Keep Actual Execution Plan enabled (Ctrl+M).
*/
DECLARE @IncidentDate4 DATE = '2025-06-15';

SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

DECLARE @IncidentDate5 DATE = '2025-06-15';

SELECT
    OrderID,
    CustomerID,
    OrderDate,
    OrderStatus,
    TotalAmount,
    SalesRegion
FROM dbo.Orders
WHERE OrderDate >= @IncidentDate5
  AND OrderDate < DATEADD(DAY, 1, @IncidentDate5)
ORDER BY OrderDate;
GO

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
EXPECTED PLAN EVIDENCE:
- Look for Index Seek on IX_Orders_OrderDate.
- Check whether a separate Sort operator is needed.
- Check actual rows and logical reads.
- Compare elapsed time, CPU time and logical reads against baseline.

The optimizer chooses the plan. If it chooses a scan, inspect table size,
selectivity, statistics and the actual plan rather than forcing an index.
*/

 /*
================================================================================
SECTION 7 - VERIFY THAT THE INDEX IS BEING USED
================================================================================
Index usage counters are cumulative since SQL Server started or the counters
were reset. Run the tuned query before checking.
*/
SELECT
    OBJECT_NAME(i.object_id) AS TableName,
    i.name AS IndexName,
    COALESCE(us.user_seeks, 0) AS UserSeeks,
    COALESCE(us.user_scans, 0) AS UserScans,
    COALESCE(us.user_lookups, 0) AS UserLookups,
    COALESCE(us.user_updates, 0) AS UserUpdates
FROM sys.indexes AS i
LEFT JOIN sys.dm_db_index_usage_stats AS us
    ON us.database_id = DB_ID()
   AND us.object_id = i.object_id
   AND us.index_id = i.index_id
WHERE i.object_id = OBJECT_ID(N'dbo.Orders');
GO

/*
Optional: inspect index size and row counts.
*/
SELECT
    i.name AS IndexName,
    SUM(ps.row_count) AS RowCount,
    SUM(ps.reserved_page_count) * 8.0 / 1024 AS ReservedMB,
    SUM(ps.used_page_count) * 8.0 / 1024 AS UsedMB
FROM sys.dm_db_partition_stats AS ps
JOIN sys.indexes AS i
    ON i.object_id = ps.object_id
   AND i.index_id = ps.index_id
WHERE ps.object_id = OBJECT_ID(N'dbo.Orders')
GROUP BY i.name;
GO

 /*
================================================================================
SECTION 8 - EVIDENCE-BASED FINDINGS REPORT
================================================================================
Run the following validation query. It confirms that the original and tuned
predicates return the same number of rows and total sales.
*/
DECLARE @IncidentDate6 DATE = '2025-06-15';

SELECT
    'Original predicate' AS QueryVersion,
    COUNT_BIG(*) AS RowsReturned,
    SUM(TotalAmount) AS TotalSales
FROM dbo.Orders
WHERE CONVERT(DATE, OrderDate) = @IncidentDate6

UNION ALL

SELECT
    'Tuned date range' AS QueryVersion,
    COUNT_BIG(*) AS RowsReturned,
    SUM(TotalAmount) AS TotalSales
FROM dbo.Orders
WHERE OrderDate >= @IncidentDate6
  AND OrderDate < DATEADD(DAY, 1, @IncidentDate6);
GO

/*
INCIDENT FINDINGS REPORT - COMPLETE USING THE ACTUAL SSMS OUTPUT.

Incident:
  Daily order report for 15 June 2025 is slow.

Evidence to record:
  1. Baseline logical reads:       ____________________
  2. Baseline CPU time:            ____________________
  3. Baseline elapsed time:        ____________________
  4. Baseline actual plan:         ____________________
  5. Rewritten-query logical reads:____________________
  6. Tuned logical reads:          ____________________
  7. Tuned CPU time:               ____________________
  8. Tuned elapsed time:           ____________________
  9. Tuned actual plan:            ____________________
 10. Rows returned by both queries:____________________

Leading cause (validate from evidence):
  A non-SARGable predicate on OrderDate, combined with the absence of a
  supporting date index, caused inefficient access to the Orders data.

Change applied:
  Replaced CONVERT(DATE, OrderDate) = @IncidentDate with a half-open date
  range and created IX_Orders_OrderDate.

Correctness validation:
  Original and tuned queries should return the same row count and total sales.

Measured impact:
  Calculate from your own results:
    Logical-read reduction (%) =
      (Baseline reads - Tuned reads) * 100.0 / Baseline reads

    Elapsed-time reduction (%) =
      (Baseline elapsed - Tuned elapsed) * 100.0 / Baseline elapsed

  Do not enter invented figures. Use the actual Messages-tab measurements.

Risks / trade-offs:
  - The index consumes storage.
  - Inserts, updates and deletes to indexed data incur maintenance overhead.
  - The benefit should be checked against the wider workload.
  - Monitor after deployment and retain a rollback plan.

Recommendation:
  Deploy the predicate rewrite and supporting index only after validating
  the measured improvement and testing the impact on other workloads.
*/

 /*
================================================================================
SECTION 9 - ROLLBACK THE TUNING CHANGE
================================================================================
Run only after you have recorded your evidence and completed the report.
*/
DROP INDEX IX_Orders_OrderDate
ON dbo.Orders;
GO

-- Verify that the test index is gone.
SELECT name, type_desc
FROM sys.indexes
WHERE object_id = OBJECT_ID(N'dbo.Orders');
GO

/*
END OF INVESTIGATION

INCIDENT REPORT:
The completed investigation report should contain:
1. Incident summary
2. Evidence collected (baseline and tuned measurements)
3. Leading cause and why the evidence supports it
4. Tuning changes performed
5. Before/after comparison
6. Correctness validation
7. Risks, rollback and monitoring recommendation
*/
