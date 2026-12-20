-- Apply staged trade events in numeric CDC_DSN order; update existing trades in place.

DECLARE @BatchID  NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @InsertedRows BIGINT = 0;
DECLARE @UpdatedRows  BIGINT = 0;
DECLARE @RowCount     BIGINT;

IF OBJECT_ID('tempdb..#StgTradeOrdered') IS NOT NULL DROP TABLE #StgTradeOrdered;
IF OBJECT_ID('tempdb..#TradeBatchAgg') IS NOT NULL DROP TABLE #TradeBatchAgg;
IF OBJECT_ID('tempdb..#TradeAlerts') IS NOT NULL DROP TABLE #TradeAlerts;

SELECT
    CDC_FLAG,
    CAST(CDC_DSN AS BIGINT) AS CDC_DSN,
    CAST(T_ID AS NUMERIC(11,0)) AS TradeID,
    CONVERT(DATETIME2(3), T_DTS, 120) AS TradeDTS,
    CAST(T_ST_ID AS CHAR(4)) AS StatusCode,
    CAST(T_TT_ID AS CHAR(3)) AS TypeCode,
    CAST(T_IS_CASH AS BIT) AS CashFlag,
    CAST(T_S_SYMB AS CHAR(15)) AS Symbol,
    CAST(T_QTY AS NUMERIC(6,0)) AS Quantity,
    CAST(T_BID_PRICE AS NUMERIC(8,2)) AS BidPrice,
    CAST(T_CA_ID AS NUMERIC(11,0)) AS AccountID,
    CAST(T_EXEC_NAME AS CHAR(64)) AS ExecutedBy,
    TRY_CAST(NULLIF(TRIM(T_TRADE_PRICE), '') AS NUMERIC(8,2)) AS TradePrice,
    TRY_CAST(NULLIF(TRIM(T_CHRG), '') AS NUMERIC(10,2)) AS Fee,
    TRY_CAST(NULLIF(TRIM(T_COMM), '') AS NUMERIC(10,2)) AS Commission,
    TRY_CAST(NULLIF(TRIM(T_TAX), '') AS NUMERIC(10,2)) AS Tax
INTO #StgTradeOrdered
FROM dbo.stg_Trade;

;WITH Ranked AS (
    SELECT *,
        ROW_NUMBER() OVER (PARTITION BY TradeID ORDER BY CDC_DSN ASC)  AS rn_first,
        ROW_NUMBER() OVER (PARTITION BY TradeID ORDER BY CDC_DSN DESC) AS rn_last,
        MAX(CASE WHEN StatusCode IN ('CMPT', 'CNCL') THEN TradeDTS END)
            OVER (PARTITION BY TradeID) AS CloseDTS
    FROM #StgTradeOrdered
)
SELECT
    l.TradeID,
    f.CDC_FLAG AS FirstFlag,
    f.TradeDTS AS CreateDTS,
    l.CloseDTS,
    l.StatusCode,
    l.TypeCode,
    l.CashFlag,
    l.Symbol,
    l.Quantity,
    l.BidPrice,
    l.AccountID,
    l.ExecutedBy,
    l.TradePrice,
    l.Fee,
    l.Commission,
    l.Tax
INTO #TradeBatchAgg
FROM Ranked AS l
INNER JOIN Ranked AS f
    ON l.TradeID = f.TradeID
    AND f.rn_first = 1
WHERE l.rn_last = 1;

CREATE UNIQUE CLUSTERED INDEX IX_TradeBatchAgg_TradeID ON #TradeBatchAgg (TradeID);

-- Update existing trades in place while preserving original create keys, dimension SKs, and BatchID.
UPDATE dt
SET
    dt.Status         = st.ST_NAME,
    dt.Type           = tt.TT_NAME,
    dt.CashFlag       = tb.CashFlag,
    dt.Quantity       = tb.Quantity,
    dt.BidPrice       = tb.BidPrice,
    dt.ExecutedBy     = tb.ExecutedBy,
    dt.TradePrice     = tb.TradePrice,
    dt.Fee            = tb.Fee,
    dt.Commission     = tb.Commission,
    dt.Tax            = tb.Tax,
    dt.SK_CloseDateID = COALESCE(xd.SK_DateID, dt.SK_CloseDateID),
    dt.SK_CloseTimeID = COALESCE(xt.SK_TimeID, dt.SK_CloseTimeID)
FROM dbo.DimTrade AS dt
INNER JOIN #TradeBatchAgg AS tb
    ON dt.TradeID = tb.TradeID
INNER JOIN dbo.StatusType AS st
    ON tb.StatusCode = st.ST_ID
INNER JOIN dbo.TradeType AS tt
    ON tb.TypeCode = tt.TT_ID
LEFT JOIN dbo.DimDate AS xd
    ON CAST(tb.CloseDTS AS DATE) = xd.DateValue
LEFT JOIN dbo.DimTime AS xt
    ON CAST(CAST(tb.CloseDTS AS TIME(0)) AS TIME(3)) = xt.TimeValue
WHERE tb.FirstFlag = 'U';

SET @UpdatedRows = @@ROWCOUNT;

-- Insert newly created trades from this batch.
INSERT INTO dbo.DimTrade (
    TradeID,
    SK_BrokerID,
    SK_CreateDateID,
    SK_CreateTimeID,
    SK_CloseDateID,
    SK_CloseTimeID,
    Status,
    Type,
    CashFlag,
    SK_SecurityID,
    SK_CompanyID,
    Quantity,
    BidPrice,
    SK_CustomerID,
    SK_AccountID,
    ExecutedBy,
    TradePrice,
    Fee,
    Commission,
    Tax,
    BatchID
)
SELECT
    tb.TradeID,
    da.SK_BrokerID,
    cd.SK_DateID,
    ct.SK_TimeID,
    xd.SK_DateID,
    xt.SK_TimeID,
    st.ST_NAME,
    tt.TT_NAME,
    tb.CashFlag,
    ds.SK_SecurityID,
    ds.SK_CompanyID,
    tb.Quantity,
    tb.BidPrice,
    da.SK_CustomerID,
    da.SK_AccountID,
    tb.ExecutedBy,
    tb.TradePrice,
    tb.Fee,
    tb.Commission,
    tb.Tax,
    @BatchID
FROM #TradeBatchAgg AS tb
INNER JOIN dbo.StatusType AS st
    ON tb.StatusCode = st.ST_ID
INNER JOIN dbo.TradeType AS tt
    ON tb.TypeCode = tt.TT_ID
INNER JOIN dbo.DimDate AS cd
    ON CAST(tb.CreateDTS AS DATE) = cd.DateValue
INNER JOIN dbo.DimTime AS ct
    ON CAST(CAST(tb.CreateDTS AS TIME(0)) AS TIME(3)) = ct.TimeValue
LEFT JOIN dbo.DimDate AS xd
    ON CAST(tb.CloseDTS AS DATE) = xd.DateValue
LEFT JOIN dbo.DimTime AS xt
    ON CAST(CAST(tb.CloseDTS AS TIME(0)) AS TIME(3)) = xt.TimeValue
INNER JOIN dbo.DimSecurity AS ds
    ON tb.Symbol = ds.Symbol
    AND ds.IsCurrent = 1
INNER JOIN dbo.DimAccount AS da
    ON tb.AccountID = da.AccountID
    AND da.IsCurrent = 1
WHERE tb.FirstFlag = 'I';

SET @InsertedRows = @@ROWCOUNT;
SET @RowCount = @UpdatedRows + @InsertedRows;

-- Log data quality alerts when commission or fee exceeds trade value.
SELECT
    CAST('Invalid trade commission' AS CHAR(50)) AS MessageText,
    CAST(CONCAT('T_ID = ', TradeID, ', T_COMM = ', Commission) AS CHAR(100)) AS MessageData
INTO #TradeAlerts
FROM #StgTradeOrdered
WHERE Commission IS NOT NULL
  AND TradePrice IS NOT NULL
  AND Commission > TradePrice * Quantity
UNION ALL
SELECT
    CAST('Invalid trade fee' AS CHAR(50)),
    CAST(CONCAT('T_ID = ', TradeID, ', T_CHRG = ', Fee) AS CHAR(100))
FROM #StgTradeOrdered
WHERE Fee IS NOT NULL
  AND TradePrice IS NOT NULL
  AND Fee > TradePrice * Quantity;

DECLARE @MsgText CHAR(50), @MsgData CHAR(100);
DECLARE alert_cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT MessageText, MessageData FROM #TradeAlerts;

OPEN alert_cur;
FETCH NEXT FROM alert_cur INTO @MsgText, @MsgData;
WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC dbo.sp_LogMessage
        @MessageText   = @MsgText,
        @MessageType   = 'Alert',
        @MessageSource = 'DimTrade',
        @MessageData   = @MsgData,
        @BatchID       = @BatchID;
    FETCH NEXT FROM alert_cur INTO @MsgText, @MsgData;
END;
CLOSE alert_cur;
DEALLOCATE alert_cur;

DROP TABLE #TradeAlerts;
DROP TABLE #TradeBatchAgg;
DROP TABLE #StgTradeOrdered;

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
