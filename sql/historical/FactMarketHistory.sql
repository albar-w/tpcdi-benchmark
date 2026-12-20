DECLARE @BatchID NUMERIC(5,0) =
    CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));

-- Step 1: Prepare historical market records
SELECT
    CAST(DM_S_SYMB AS CHAR(15)) AS Symbol,
    CONVERT(DATE, DM_DATE, 23) AS MarketDate,
    CAST(DM_CLOSE AS NUMERIC(8,2)) AS ClosePrice,
    CAST(DM_HIGH AS NUMERIC(8,2)) AS DayHigh,
    CAST(DM_LOW AS NUMERIC(8,2)) AS DayLow,
    CAST(DM_VOL AS NUMERIC(12,0)) AS Volume
INTO #MarketInput
FROM dbo.stg_DailyMarket_Historical;

-- Ensure one market record per security per day
CREATE UNIQUE CLUSTERED INDEX IX_MarketInput
ON #MarketInput (Symbol, MarketDate);

-- Step 2: Prepare historical prices
SELECT
    Symbol,
    MarketDate,
    DayHigh,
    DayLow
INTO #MarketPrices
FROM #MarketInput;

-- Step 3: Resolve historical dimension versions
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
    AND m.MarketDate >= s.EffectiveDate
    AND m.MarketDate < s.EndDate

LEFT JOIN dbo.DimCompany AS c
    ON s.SK_CompanyID = c.SK_CompanyID

LEFT JOIN dbo.DimDate AS d
    ON m.MarketDate = d.DateValue;

-- Step 4: Execute shared calculations
:r /sql/common/FactMarketHistory_prepare.sql
:r /sql/common/FactMarketHistory_rolling_historical.sql
:r /sql/common/FactMarketHistory_calculations.sql