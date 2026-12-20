-- Load dbo.FactWatches from dbo.stg_WatchHistory_Historical.

DECLARE @BatchID  NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @RowCount BIGINT;

;WITH NumberedWatches AS (
    SELECT
        CAST(W_C_ID AS NUMERIC(11,0)) AS CustomerID,
        CAST(W_S_SYMB AS CHAR(15)) AS Symbol,
        CONVERT(DATETIME2(3), W_DTS, 120) AS WatchDTS,
        W_ACTION,
        ROW_NUMBER() OVER (
            PARTITION BY CAST(W_C_ID AS NUMERIC(11,0)), CAST(W_S_SYMB AS CHAR(15)), W_ACTION
            ORDER BY CONVERT(DATETIME2(3), W_DTS, 120)
        ) AS ActionSeq
    FROM dbo.stg_WatchHistory_Historical
),
PairedWatches AS (
    SELECT
        a.CustomerID,
        a.Symbol,
        CAST(a.WatchDTS AS DATE) AS DatePlaced,
        CAST(c.WatchDTS AS DATE) AS DateRemoved
    FROM NumberedWatches AS a
    LEFT JOIN NumberedWatches AS c
        ON a.CustomerID = c.CustomerID
        AND a.Symbol = c.Symbol
        AND a.ActionSeq = c.ActionSeq
        AND c.W_ACTION = 'CNCL'
    WHERE a.W_ACTION = 'ACTV'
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
FROM PairedWatches AS pw
INNER JOIN dbo.DimCustomer AS dc
    ON pw.CustomerID = dc.CustomerID
    AND pw.DatePlaced >= dc.EffectiveDate
    AND pw.DatePlaced < dc.EndDate
INNER JOIN dbo.DimSecurity AS ds
    ON pw.Symbol = ds.Symbol
    AND pw.DatePlaced >= ds.EffectiveDate
    AND pw.DatePlaced < ds.EndDate
INNER JOIN dbo.DimDate AS dp
    ON pw.DatePlaced = dp.DateValue
LEFT JOIN dbo.DimDate AS dr
    ON pw.DateRemoved = dr.DateValue;

SET @RowCount = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
