-- Independently recalculate metrics for 20 records per batch

SELECT
    s.Symbol,
    c.CompanyID,
    d.DateValue AS MarketDate,
    f.*
INTO #ValidationPrices
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
JOIN dbo.DimCompany AS c
    ON f.SK_CompanyID = c.SK_CompanyID
JOIN dbo.DimDate AS d
    ON f.SK_DateID = d.SK_DateID;

CREATE CLUSTERED INDEX IX_ValidationPrices
ON #ValidationPrices (Symbol, MarketDate);

;WITH RankedSample AS (
    SELECT *,
        ROW_NUMBER() OVER (
        PARTITION BY BatchID
        ORDER BY CHECKSUM(Symbol, MarketDate), Symbol, MarketDate
        ) AS SampleRank
    FROM #ValidationPrices
),

MarketSample AS (
    SELECT *
    FROM RankedSample
    WHERE SampleRank <= 1000
)

SELECT
    m.BatchID,
    COUNT_BIG(*) AS TestedRecords,

    COUNT_BIG(
        CASE
            WHEN m.FiftyTwoWeekHigh <> hi.DayHigh
              OR m.SK_FiftyTwoWeekHighDate <> hi.SK_DateID
            THEN 1
        END
    ) AS IncorrectHighs,

    COUNT_BIG(
        CASE
            WHEN m.FiftyTwoWeekLow <> lo.DayLow
              OR m.SK_FiftyTwoWeekLowDate <> lo.SK_DateID
            THEN 1
        END
    ) AS IncorrectLows,

    COUNT_BIG(
    CASE
        WHEN m.PERatio <> ep.ExpectedPERatio
          OR (
              m.PERatio IS NULL
              AND ep.ExpectedPERatio IS NOT NULL
          )
          OR (
              m.PERatio IS NOT NULL
              AND ep.ExpectedPERatio IS NULL
          )
        THEN 1
    END
    ) AS IncorrectPERatios

FROM MarketSample AS m

CROSS APPLY (
    SELECT TOP (1)
        p.DayHigh,
        p.SK_DateID
    FROM #ValidationPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY p.DayHigh DESC, p.MarketDate ASC
) AS hi

CROSS APPLY (
    SELECT TOP (1)
        p.DayLow,
        p.SK_DateID
    FROM #ValidationPrices AS p
    WHERE p.Symbol = m.Symbol
      AND p.MarketDate > DATEADD(YEAR, -1, m.MarketDate)
      AND p.MarketDate <= m.MarketDate
    ORDER BY p.DayLow ASC, p.MarketDate ASC
) AS lo

OUTER APPLY (
    SELECT SUM(fin.FI_BASIC_EPS) AS TotalEPS
    FROM dbo.Financial AS fin
    JOIN dbo.DimCompany AS c
        ON fin.SK_CompanyID = c.SK_CompanyID
    WHERE c.CompanyID = m.CompanyID
      AND fin.FI_QTR_START_DATE >=
          DATEADD(
              QUARTER,
              DATEDIFF(QUARTER, 0, m.MarketDate) - 4,
              0
          )
      AND fin.FI_QTR_START_DATE <
          DATEADD(
              QUARTER,
              DATEDIFF(QUARTER, 0, m.MarketDate),
              0
          )
) AS e

CROSS APPLY (
    SELECT CAST(
        m.ClosePrice / NULLIF(e.TotalEPS, 0)
        AS NUMERIC(10,2)
    ) AS ExpectedPERatio
) AS ep

GROUP BY m.BatchID
ORDER BY m.BatchID;

DROP TABLE #ValidationPrices;