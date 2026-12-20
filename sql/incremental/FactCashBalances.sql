-- Insert daily net cash balances carrying forward each account's prior DW balance.

DECLARE @BatchID   NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE         = CONVERT(DATE, SESSION_CONTEXT(N'BatchDate'), 23);
DECLARE @SK_DateID NUMERIC(11,0) = (SELECT SK_DateID FROM dbo.DimDate WHERE DateValue = @BatchDate);
DECLARE @RowCount  BIGINT;

IF @SK_DateID IS NULL
    THROW 50021, 'FactCashBalances incremental requires BatchDate in DimDate.', 1;

IF OBJECT_ID('tempdb..#CashBatch') IS NOT NULL DROP TABLE #CashBatch;

SELECT
    CAST(CT_CA_ID AS NUMERIC(11,0)) AS AccountID,
    SUM(CAST(CT_AMT AS NUMERIC(15,2))) AS BatchAmount
INTO #CashBatch
FROM dbo.stg_CashTransaction
GROUP BY CAST(CT_CA_ID AS NUMERIC(11,0));

;WITH PriorBalances AS (
    SELECT
        da.AccountID,
        fcb.Cash AS PriorCash,
        ROW_NUMBER() OVER (
            PARTITION BY da.AccountID
            ORDER BY fcb.SK_DateID DESC
        ) AS rn
    FROM dbo.FactCashBalances AS fcb
    INNER JOIN dbo.DimAccount AS da
        ON fcb.SK_AccountID = da.SK_AccountID
    WHERE EXISTS (
        SELECT 1 FROM #CashBatch AS cb WHERE cb.AccountID = da.AccountID
    )
)
INSERT INTO dbo.FactCashBalances (
    SK_CustomerID,
    SK_AccountID,
    SK_DateID,
    Cash,
    BatchID
)
SELECT
    da.SK_CustomerID,
    da.SK_AccountID,
    @SK_DateID,
    COALESCE(pb.PriorCash, 0.00) + cb.BatchAmount,
    @BatchID
FROM #CashBatch AS cb
INNER JOIN dbo.DimAccount AS da
    ON cb.AccountID = da.AccountID
    AND da.IsCurrent = 1
LEFT JOIN PriorBalances AS pb
    ON cb.AccountID = pb.AccountID
    AND pb.rn = 1;

SET @RowCount = @@ROWCOUNT;
DROP TABLE #CashBatch;

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
