-- Apply incremental watch placements and removals; removals match by natural keys.

DECLARE @BatchID      NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @UpdatedRows  BIGINT = 0;
DECLARE @InsertedRows BIGINT = 0;
DECLARE @RowCount     BIGINT;

IF OBJECT_ID('tempdb..#WatchBatch') IS NOT NULL DROP TABLE #WatchBatch;

SELECT
    CAST(CDC_DSN AS BIGINT) AS CDC_DSN,
    CAST(W_C_ID AS NUMERIC(11,0)) AS CustomerID,
    CAST(W_S_SYMB AS CHAR(15)) AS Symbol,
    CAST(CONVERT(DATETIME2(3), W_DTS, 120) AS DATE) AS WatchDate,
    W_ACTION
INTO #WatchBatch
FROM dbo.stg_WatchHistory;

-- Close previously open watches when a CNCL precedes any same-batch ACTV for that pair.
;WITH FirstActv AS (
    SELECT CustomerID, Symbol, MIN(CDC_DSN) AS FirstActvDSN
    FROM #WatchBatch
    WHERE W_ACTION = 'ACTV'
    GROUP BY CustomerID, Symbol
),
PriorRemovals AS (
    SELECT
        wb.CustomerID,
        wb.Symbol,
        wb.WatchDate
    FROM #WatchBatch AS wb
    LEFT JOIN FirstActv AS fa
        ON wb.CustomerID = fa.CustomerID
        AND wb.Symbol = fa.Symbol
    WHERE wb.W_ACTION = 'CNCL'
      AND (fa.FirstActvDSN IS NULL OR wb.CDC_DSN < fa.FirstActvDSN)
)
UPDATE fw
SET
    fw.SK_DateID_DateRemoved = dd.SK_DateID,
    fw.BatchID               = @BatchID
FROM dbo.FactWatches AS fw
INNER JOIN dbo.DimCustomer AS dc
    ON fw.SK_CustomerID = dc.SK_CustomerID
INNER JOIN dbo.DimSecurity AS ds
    ON fw.SK_SecurityID = ds.SK_SecurityID
INNER JOIN PriorRemovals AS pr
    ON dc.CustomerID = pr.CustomerID
    AND ds.Symbol = pr.Symbol
INNER JOIN dbo.DimDate AS dd
    ON pr.WatchDate = dd.DateValue
WHERE fw.SK_DateID_DateRemoved IS NULL;

SET @UpdatedRows = @@ROWCOUNT;

-- Insert new watches placed in this batch, pairing any subsequent same-batch CNCL.
;WITH SameBatchActv AS (
    SELECT
        CustomerID,
        Symbol,
        WatchDate,
        CDC_DSN,
        ROW_NUMBER() OVER (PARTITION BY CustomerID, Symbol ORDER BY CDC_DSN) AS SeqNum
    FROM #WatchBatch
    WHERE W_ACTION = 'ACTV'
),
SameBatchCncl AS (
    SELECT
        wb.CustomerID,
        wb.Symbol,
        wb.WatchDate,
        ROW_NUMBER() OVER (PARTITION BY wb.CustomerID, wb.Symbol ORDER BY wb.CDC_DSN) AS SeqNum
    FROM #WatchBatch AS wb
    WHERE wb.W_ACTION = 'CNCL'
      AND EXISTS (
          SELECT 1 FROM SameBatchActv AS a
          WHERE a.CustomerID = wb.CustomerID
            AND a.Symbol = wb.Symbol
            AND a.CDC_DSN < wb.CDC_DSN
      )
)
INSERT INTO dbo.FactWatches (
    SK_CustomerID,
    SK_SecurityID,
    SK_DateID_DatePlaced,
    SK_DateID_DateRemoved,
    BatchID
)
SELECT
    dc.SK_CustomerID,
    ds.SK_SecurityID,
    dp.SK_DateID,
    dr.SK_DateID,
    @BatchID
FROM SameBatchActv AS a
LEFT JOIN SameBatchCncl AS c
    ON a.CustomerID = c.CustomerID
    AND a.Symbol = c.Symbol
    AND a.SeqNum = c.SeqNum
INNER JOIN dbo.DimCustomer AS dc
    ON a.CustomerID = dc.CustomerID
    AND dc.IsCurrent = 1
INNER JOIN dbo.DimSecurity AS ds
    ON a.Symbol = ds.Symbol
    AND ds.IsCurrent = 1
INNER JOIN dbo.DimDate AS dp
    ON a.WatchDate = dp.DateValue
LEFT JOIN dbo.DimDate AS dr
    ON c.WatchDate = dr.DateValue;

SET @InsertedRows = @@ROWCOUNT;
SET @RowCount = @UpdatedRows + @InsertedRows;

DROP TABLE #WatchBatch;

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
