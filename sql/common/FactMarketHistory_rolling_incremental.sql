-- Calculate rolling extrema only for incoming market records

SELECT
    m.Symbol,
    m.MarketDate,
    hi.DayHigh AS FiftyTwoWeekHigh,
    lo.DayLow AS FiftyTwoWeekLow

INTO #MarketRolling

FROM #MarketInput AS m

CROSS APPLY (
    SELECT TOP (1)
        p.DayHigh
    FROM #MarketPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY
        p.DayHigh DESC,
        p.MarketDate ASC
) AS hi

CROSS APPLY (
    SELECT TOP (1)
        p.DayLow
    FROM #MarketPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY
        p.DayLow ASC,
        p.MarketDate ASC
) AS lo;