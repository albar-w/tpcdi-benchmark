-- Load dbo.FactHoldings from dbo.stg_HoldingHistory_Historical and dbo.DimTrade.

DECLARE @BatchID  NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @RowCount BIGINT;

INSERT INTO dbo.FactHoldings (
    TradeID,
    CurrentTradeID,
    SK_CustomerID,
    SK_AccountID,
    SK_SecurityID,
    SK_CompanyID,
    SK_DateID,
    SK_TimeID,
    CurrentPrice,
    CurrentHolding,
    BatchID
)
SELECT
    CAST(hh.HH_H_T_ID AS NUMERIC(11,0)),
    CAST(hh.HH_T_ID AS NUMERIC(11,0)),
    dt.SK_CustomerID,
    dt.SK_AccountID,
    dt.SK_SecurityID,
    dt.SK_CompanyID,
    dt.SK_CloseDateID,
    dt.SK_CloseTimeID,
    dt.TradePrice,
    CAST(hh.HH_AFTER_QTY AS NUMERIC(6,0)),
    @BatchID
FROM dbo.stg_HoldingHistory_Historical AS hh
INNER JOIN dbo.DimTrade AS dt
    ON CAST(hh.HH_T_ID AS NUMERIC(11,0)) = dt.TradeID;

SET @RowCount = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
