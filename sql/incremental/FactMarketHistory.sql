DECLARE @BatchID NUMERIC(5,0) =
    CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));

DECLARE @MinDate DATE;
DECLARE @MaxDate DATE;

-- Step 1: Prepare new market records
SELECT
    CAST(DM_S_SYMB AS CHAR(15)) AS Symbol,
    CONVERT(DATE, DM_DATE, 23) AS MarketDate,
    CAST(DM_CLOSE AS NUMERIC(8,2)) AS ClosePrice,
    CAST(DM_HIGH AS NUMERIC(8,2)) AS DayHigh,
    CAST(DM_LOW AS NUMERIC(8,2)) AS DayLow,
    CAST(DM_VOL AS NUMERIC(12,0)) AS Volume
INTO #MarketInput
FROM dbo.stg_DailyMarket;

-- Ensure one market record per security per day
CREATE UNIQUE CLUSTERED INDEX IX_MarketInput
ON #MarketInput (Symbol, MarketDate);

SELECT
    @MinDate = MIN(MarketDate),
    @MaxDate = MAX(MarketDate)
FROM #MarketInput;

-- Step 2: Prepare price history from new records
SELECT
    Symbol,
    MarketDate,
    DayHigh,
    DayLow
INTO #MarketPrices
FROM #MarketInput;

-- Include relevant prices from previous batches
INSERT INTO #MarketPrices (
    Symbol,
    MarketDate,
    DayHigh,
    DayLow
)
SELECT
    s.Symbol,
    d.DateValue,
    f.DayHigh,
    f.DayLow
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
JOIN dbo.DimDate AS d
    ON f.SK_DateID = d.SK_DateID
WHERE f.BatchID < @BatchID
  AND d.DateValue > DATEADD(YEAR, -1, @MinDate)
  AND d.DateValue <= @MaxDate
  AND EXISTS (
      SELECT 1
      FROM #MarketInput AS m
      WHERE m.Symbol = s.Symbol
  );

-- Step 3: Resolve current dimension versions
SELECT
    m.Symbol,
    m.MarketDate,
    m.ClosePrice,
    m.DayHigh,
    m.DayLow,
    m.Volume,

    s.SK_SecurityID,
    s.SK_CompanyID,
    s.Dividend,

    c.CompanyID,
    d.SK_DateID,

    YEAR(m.MarketDate) * 4
        + DATEPART(QUARTER, m.MarketDate) - 1
        AS MarketQuarter

INTO #MarketResolved

FROM #MarketInput AS m

LEFT JOIN dbo.DimSecurity AS s
    ON m.Symbol = s.Symbol
    AND s.IsCurrent = 1

LEFT JOIN dbo.DimCompany AS c
    ON s.SK_CompanyID = c.SK_CompanyID

LEFT JOIN dbo.DimDate AS d
    ON m.MarketDate = d.DateValue;

-- Step 4: Execute shared calculations
:r /sql/common/FactMarketHistory_prepare.sql
:r /sql/common/FactMarketHistory_rolling_incremental.sql
:r /sql/common/FactMarketHistory_calculations.sql