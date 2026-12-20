-- Suppress expected NULL aggregate warnings for non-trading days
SET ANSI_WARNINGS OFF;

-- Generate a continuous calendar for each security
;WITH SymbolBounds AS (
    SELECT
        Symbol,
        MIN(MarketDate) AS FirstDate,
        MAX(MarketDate) AS LastDate
    FROM #MarketPrices
    GROUP BY Symbol
),

CalendarPrices AS (
    SELECT
        b.Symbol,
        d.DateValue AS MarketDate,
        p.MarketDate AS TradingDate,
        p.DayHigh,
        p.DayLow
    FROM SymbolBounds AS b

    JOIN dbo.DimDate AS d
        ON d.DateValue BETWEEN b.FirstDate AND b.LastDate

    LEFT JOIN #MarketPrices AS p
        ON p.Symbol = b.Symbol
        AND p.MarketDate = d.DateValue
),

RollingPrices AS (
    SELECT
        Symbol,
        MarketDate,
        TradingDate,

        MAX(DayHigh) OVER (
            PARTITION BY Symbol
            ORDER BY MarketDate
            ROWS BETWEEN 364 PRECEDING AND CURRENT ROW
        ) AS High365,

        MIN(DayLow) OVER (
            PARTITION BY Symbol
            ORDER BY MarketDate
            ROWS BETWEEN 364 PRECEDING AND CURRENT ROW
        ) AS Low365,

        MAX(DayHigh) OVER (
            PARTITION BY Symbol
            ORDER BY MarketDate
            ROWS BETWEEN 365 PRECEDING AND CURRENT ROW
        ) AS High366,

        MIN(DayLow) OVER (
            PARTITION BY Symbol
            ORDER BY MarketDate
            ROWS BETWEEN 365 PRECEDING AND CURRENT ROW
        ) AS Low366

    FROM CalendarPrices
)

SELECT
    Symbol,
    MarketDate,

    CASE
        WHEN DATEDIFF(
            DAY, DATEADD(YEAR, -1, MarketDate), MarketDate
        ) = 366
        THEN High366
        ELSE High365
    END AS FiftyTwoWeekHigh,

    CASE
        WHEN DATEDIFF(
            DAY, DATEADD(YEAR, -1, MarketDate), MarketDate
        ) = 366
        THEN Low366
        ELSE Low365
    END AS FiftyTwoWeekLow

INTO #MarketRolling

FROM RollingPrices
WHERE TradingDate IS NOT NULL;

SET ANSI_WARNINGS ON;

