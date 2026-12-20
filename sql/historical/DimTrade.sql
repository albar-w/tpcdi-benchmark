-- Load dbo.DimTrade from dbo.stg_Trade_Historical and dbo.stg_TradeHistory.

DECLARE @BatchID  NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @RowCount BIGINT;

IF OBJECT_ID('tempdb..#TradeAgg') IS NOT NULL DROP TABLE #TradeAgg;
IF OBJECT_ID('tempdb..#TradeAlerts') IS NOT NULL DROP TABLE #TradeAlerts;

-- Aggregate create and close timestamps from TradeHistory per trade.
SELECT
    CAST(th.TH_T_ID AS NUMERIC(11,0)) AS TradeID,
    MIN(CONVERT(DATETIME2(3), th.TH_DTS, 120)) AS EarliestDTS,
    MIN(CASE
        WHEN (th.TH_ST_ID = 'SBMT' AND t.T_TT_ID IN ('TMB', 'TMS'))
          OR th.TH_ST_ID = 'PNDG'
        THEN CONVERT(DATETIME2(3), th.TH_DTS, 120)
    END) AS CreateDTS,
    MAX(CASE
        WHEN th.TH_ST_ID IN ('CMPT', 'CNCL')
        THEN CONVERT(DATETIME2(3), th.TH_DTS, 120)
    END) AS CloseDTS
INTO #TradeAgg
FROM dbo.stg_TradeHistory AS th
INNER JOIN dbo.stg_Trade_Historical AS t
    ON CAST(th.TH_T_ID AS NUMERIC(11,0)) = CAST(t.T_ID AS NUMERIC(11,0))
GROUP BY CAST(th.TH_T_ID AS NUMERIC(11,0));

CREATE UNIQUE CLUSTERED INDEX IX_TradeAgg_TradeID ON #TradeAgg (TradeID);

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
    ta.TradeID,
    da.SK_BrokerID,
    cd.SK_DateID,
    ct.SK_TimeID,
    xd.SK_DateID,
    xt.SK_TimeID,
    st.ST_NAME,
    tt.TT_NAME,
    CAST(t.T_IS_CASH AS BIT),
    ds.SK_SecurityID,
    ds.SK_CompanyID,
    CAST(t.T_QTY AS NUMERIC(6,0)),
    CAST(t.T_BID_PRICE AS NUMERIC(8,2)),
    da.SK_CustomerID,
    da.SK_AccountID,
    CAST(t.T_EXEC_NAME AS CHAR(64)),
    TRY_CAST(NULLIF(TRIM(t.T_TRADE_PRICE), '') AS NUMERIC(8,2)),
    TRY_CAST(NULLIF(TRIM(t.T_CHRG), '') AS NUMERIC(10,2)),
    TRY_CAST(NULLIF(TRIM(t.T_COMM), '') AS NUMERIC(10,2)),
    TRY_CAST(NULLIF(TRIM(t.T_TAX), '') AS NUMERIC(10,2)),
    @BatchID
FROM dbo.stg_Trade_Historical AS t
INNER JOIN #TradeAgg AS ta
    ON CAST(t.T_ID AS NUMERIC(11,0)) = ta.TradeID
INNER JOIN dbo.StatusType AS st
    ON CAST(t.T_ST_ID AS CHAR(4)) = st.ST_ID
INNER JOIN dbo.TradeType AS tt
    ON CAST(t.T_TT_ID AS CHAR(3)) = tt.TT_ID
INNER JOIN dbo.DimDate AS cd
    ON CAST(ta.CreateDTS AS DATE) = cd.DateValue
INNER JOIN dbo.DimTime AS ct
    ON CAST(CAST(ta.CreateDTS AS TIME(0)) AS TIME(3)) = ct.TimeValue
LEFT JOIN dbo.DimDate AS xd
    ON CAST(ta.CloseDTS AS DATE) = xd.DateValue
LEFT JOIN dbo.DimTime AS xt
    ON CAST(CAST(ta.CloseDTS AS TIME(0)) AS TIME(3)) = xt.TimeValue
INNER JOIN dbo.DimSecurity AS ds
    ON CAST(t.T_S_SYMB AS CHAR(15)) = ds.Symbol
    AND CAST(ta.EarliestDTS AS DATE) >= ds.EffectiveDate
    AND CAST(ta.EarliestDTS AS DATE) < ds.EndDate
INNER JOIN dbo.DimAccount AS da
    ON CAST(t.T_CA_ID AS NUMERIC(11,0)) = da.AccountID
    AND CAST(ta.EarliestDTS AS DATE) >= da.EffectiveDate
    AND CAST(ta.EarliestDTS AS DATE) < da.EndDate;

SET @RowCount = @@ROWCOUNT;

-- Log data quality alerts when commission or fee exceeds trade value.
SELECT
    CAST('Invalid trade commission' AS CHAR(50)) AS MessageText,
    CAST(CONCAT('T_ID = ', CAST(t.T_ID AS NUMERIC(11,0)), ', T_COMM = ', NULLIF(TRIM(t.T_COMM), '')) AS CHAR(100)) AS MessageData
INTO #TradeAlerts
FROM dbo.stg_Trade_Historical AS t
WHERE TRY_CAST(NULLIF(TRIM(t.T_COMM), '') AS NUMERIC(10,2)) IS NOT NULL
  AND TRY_CAST(NULLIF(TRIM(t.T_TRADE_PRICE), '') AS NUMERIC(8,2)) IS NOT NULL
  AND TRY_CAST(NULLIF(TRIM(t.T_COMM), '') AS NUMERIC(10,2))
      > TRY_CAST(NULLIF(TRIM(t.T_TRADE_PRICE), '') AS NUMERIC(8,2)) * CAST(t.T_QTY AS NUMERIC(6,0))
UNION ALL
SELECT
    CAST('Invalid trade fee' AS CHAR(50)),
    CAST(CONCAT('T_ID = ', CAST(t.T_ID AS NUMERIC(11,0)), ', T_CHRG = ', NULLIF(TRIM(t.T_CHRG), '')) AS CHAR(100))
FROM dbo.stg_Trade_Historical AS t
WHERE TRY_CAST(NULLIF(TRIM(t.T_CHRG), '') AS NUMERIC(10,2)) IS NOT NULL
  AND TRY_CAST(NULLIF(TRIM(t.T_TRADE_PRICE), '') AS NUMERIC(8,2)) IS NOT NULL
  AND TRY_CAST(NULLIF(TRIM(t.T_CHRG), '') AS NUMERIC(10,2))
      > TRY_CAST(NULLIF(TRIM(t.T_TRADE_PRICE), '') AS NUMERIC(8,2)) * CAST(t.T_QTY AS NUMERIC(6,0));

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
DROP TABLE #TradeAgg;

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
