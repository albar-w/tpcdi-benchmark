-- Load dbo.FactCashBalances from dbo.stg_CashTransaction_Historical with cumulative account balances.

DECLARE @BatchID  NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @RowCount BIGINT;

;WITH DailyCash AS (
    SELECT
        CAST(CT_CA_ID AS NUMERIC(11,0)) AS AccountID,
        CAST(CONVERT(DATETIME2(3), CT_DTS, 120) AS DATE) AS CashDate,
        SUM(CAST(CT_AMT AS NUMERIC(15,2))) AS DailyAmount
    FROM dbo.stg_CashTransaction_Historical
    GROUP BY
        CAST(CT_CA_ID AS NUMERIC(11,0)),
        CAST(CONVERT(DATETIME2(3), CT_DTS, 120) AS DATE)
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
    dd.SK_DateID,
    SUM(dc.DailyAmount) OVER (
        PARTITION BY dc.AccountID
        ORDER BY dd.SK_DateID
        ROWS UNBOUNDED PRECEDING
    ) AS Cash,
    @BatchID
FROM DailyCash AS dc
INNER JOIN dbo.DimAccount AS da
    ON dc.AccountID = da.AccountID
    AND dc.CashDate >= da.EffectiveDate
    AND dc.CashDate < da.EndDate
INNER JOIN dbo.DimDate AS dd
    ON dc.CashDate = dd.DateValue;

SET @RowCount = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
