-- Shared FactMarketHistory calculations
-- Used by historical and incremental transformations

DECLARE @SourceCount BIGINT;
DECLARE @RowCount BIGINT;

SELECT @SourceCount = COUNT_BIG(*)
FROM #MarketInput;

-- Step 1: Validate dimension lookups
IF EXISTS (
    SELECT 1
    FROM #MarketResolved
    WHERE SK_SecurityID IS NULL
       OR SK_CompanyID IS NULL
       OR CompanyID IS NULL
       OR SK_DateID IS NULL
)
    THROW 50010, 'Missing FactMarketHistory dimension reference.', 1;

IF (SELECT COUNT_BIG(*) FROM #MarketResolved) <> @SourceCount
    THROW 50011, 'Ambiguous FactMarketHistory dimension reference.', 1;

-- Index price history for rolling range lookups
CREATE UNIQUE CLUSTERED INDEX IX_MarketPrices
ON #MarketPrices (Symbol, MarketDate);

-- Step 2: Identify required company-quarter combinations
;WITH RequiredQuarters AS (
    SELECT DISTINCT
        CompanyID,
        MarketQuarter
    FROM #MarketResolved
),

-- Resolve financial reports to natural company identifiers
CompanyEPS AS (
    SELECT
        c.CompanyID,
        CAST(f.FI_YEAR AS INT) * 4
            + CAST(f.FI_QTR AS INT) - 1
            AS FinancialQuarter,

        f.FI_BASIC_EPS

    FROM dbo.Financial AS f

    JOIN dbo.DimCompany AS c
        ON f.SK_CompanyID = c.SK_CompanyID
)

-- Step 3: Calculate trailing quarterly earnings
SELECT
    r.CompanyID,
    r.MarketQuarter,
    COUNT_BIG(f.FinancialQuarter) AS EarningsCount,
    SUM(f.FI_BASIC_EPS) AS TrailingEPS

INTO #QuarterEarnings

FROM RequiredQuarters AS r

LEFT JOIN CompanyEPS AS f
    ON r.CompanyID = f.CompanyID
    AND f.FinancialQuarter >= r.MarketQuarter - 4
    AND f.FinancialQuarter < r.MarketQuarter

GROUP BY
    r.CompanyID,
    r.MarketQuarter;

CREATE UNIQUE CLUSTERED INDEX IX_QuarterEarnings
ON #QuarterEarnings (CompanyID, MarketQuarter);

-- Step 4: Calculate market metrics and insert records
INSERT INTO dbo.FactMarketHistory (
    SK_SecurityID,
    SK_CompanyID,
    SK_DateID,
    PERatio,
    Yield,
    FiftyTwoWeekHigh,
    SK_FiftyTwoWeekHighDate,
    FiftyTwoWeekLow,
    SK_FiftyTwoWeekLowDate,
    ClosePrice,
    DayHigh,
    DayLow,
    Volume,
    BatchID
)
SELECT
    m.SK_SecurityID,
    m.SK_CompanyID,
    m.SK_DateID,

    -- Price-to-earnings ratio
    CAST(
        m.ClosePrice / NULLIF(e.TrailingEPS, 0)
        AS NUMERIC(10,2)
    ),

    -- Dividend yield
    CAST(
        100.0 * m.Dividend / NULLIF(m.ClosePrice, 0)
        AS NUMERIC(5,2)
    ),

    -- 52-week high and corresponding date
    hi.DayHigh,
    hd.SK_DateID,

    -- 52-week low and corresponding date
    lo.DayLow,
    ld.SK_DateID,

    m.ClosePrice,
    m.DayHigh,
    m.DayLow,
    m.Volume,
    @BatchID

FROM #MarketResolved AS m

LEFT JOIN #QuarterEarnings AS e
    ON m.CompanyID = e.CompanyID
    AND m.MarketQuarter = e.MarketQuarter

-- Find the highest price within the preceding year
CROSS APPLY (
    SELECT TOP (1)
        p.DayHigh,
        p.MarketDate
    FROM #MarketPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY
        p.DayHigh DESC,
        p.MarketDate ASC
) AS hi

-- Find the lowest price within the preceding year
CROSS APPLY (
    SELECT TOP (1)
        p.DayLow,
        p.MarketDate
    FROM #MarketPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY
        p.DayLow ASC,
        p.MarketDate ASC
) AS lo

-- Resolve dates corresponding to rolling extrema
LEFT JOIN dbo.DimDate AS hd
    ON hi.MarketDate = hd.DateValue

LEFT JOIN dbo.DimDate AS ld
    ON lo.MarketDate = ld.DateValue;

-- Step 5: Validate inserted row count
SET @RowCount = ROWCOUNT_BIG();

IF @RowCount <> @SourceCount
    THROW 50012, 'FactMarketHistory source and target row counts do not match.', 1;

-- Step 6: Log missing earnings alerts
INSERT INTO dbo.DImessages (
    MessageDateAndTime,
    BatchID,
    MessageSource,
    MessageText,
    MessageType,
    MessageData
)
SELECT
    SYSUTCDATETIME(),
    @BatchID,
    'FactMarketHistory',
    'No earnings for company',
    'Alert',
    CONCAT('DM_S_SYMB = ', RTRIM(m.Symbol))

FROM #MarketResolved AS m

JOIN #QuarterEarnings AS e
    ON m.CompanyID = e.CompanyID
    AND m.MarketQuarter = e.MarketQuarter

WHERE e.EarningsCount = 0;

-- Step 7: Clean up
DROP TABLE #QuarterEarnings;
DROP TABLE #MarketResolved;
DROP TABLE #MarketPrices;
DROP TABLE #MarketInput;

-- Step 8: Report inserted fact records
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;