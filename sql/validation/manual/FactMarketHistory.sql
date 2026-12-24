SELECT
    'Invalid dimension references' AS Validation,
    COUNT_BIG(*) AS Violations
FROM dbo.FactMarketHistory AS f
LEFT JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
LEFT JOIN dbo.DimCompany AS c
    ON f.SK_CompanyID = c.SK_CompanyID
LEFT JOIN dbo.DimDate AS d
    ON f.SK_DateID = d.SK_DateID
LEFT JOIN dbo.DimDate AS h
    ON f.SK_FiftyTwoWeekHighDate = h.SK_DateID
LEFT JOIN dbo.DimDate AS l
    ON f.SK_FiftyTwoWeekLowDate = l.SK_DateID
WHERE s.SK_SecurityID IS NULL
   OR c.SK_CompanyID IS NULL
   OR d.SK_DateID IS NULL
   OR h.SK_DateID IS NULL
   OR l.SK_DateID IS NULL

UNION ALL

SELECT
    'Incorrect security-company relationships',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
WHERE f.SK_CompanyID <> s.SK_CompanyID

UNION ALL

SELECT
    'Incorrect historical security version',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
JOIN dbo.DimDate AS d
    ON f.SK_DateID = d.SK_DateID
WHERE f.BatchID = 1
  AND (
      d.DateValue < s.EffectiveDate
      OR d.DateValue >= s.EndDate
  )

UNION ALL

SELECT
    'Incorrect incremental security version',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
WHERE f.BatchID > 1
  AND s.IsCurrent <> 1

UNION ALL

SELECT
    'Duplicate security-date records',
    COUNT_BIG(*)
FROM (
    SELECT
        s.Symbol,
        f.SK_DateID
    FROM dbo.FactMarketHistory AS f
    JOIN dbo.DimSecurity AS s
        ON f.SK_SecurityID = s.SK_SecurityID
    GROUP BY s.Symbol, f.SK_DateID
    HAVING COUNT(*) > 1
) AS Duplicates

UNION ALL

SELECT
    'Invalid price ranges',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory
WHERE DayLow > ClosePrice
   OR DayHigh < ClosePrice
   OR FiftyTwoWeekHigh < DayHigh
   OR FiftyTwoWeekLow > DayLow
   OR FiftyTwoWeekHigh < FiftyTwoWeekLow

UNION ALL

SELECT
    'Invalid rolling dates',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimDate AS d
    ON f.SK_DateID = d.SK_DateID
JOIN dbo.DimDate AS h
    ON f.SK_FiftyTwoWeekHighDate = h.SK_DateID
JOIN dbo.DimDate AS l
    ON f.SK_FiftyTwoWeekLowDate = l.SK_DateID
WHERE h.DateValue > d.DateValue
   OR l.DateValue > d.DateValue
   OR h.DateValue <= DATEADD(YEAR, -1, d.DateValue)
   OR l.DateValue <= DATEADD(YEAR, -1, d.DateValue)

UNION ALL

SELECT
    'Incorrect dividend yield',
    COUNT_BIG(*)
FROM dbo.FactMarketHistory AS f
JOIN dbo.DimSecurity AS s
    ON f.SK_SecurityID = s.SK_SecurityID
WHERE f.ClosePrice = 0
   OR f.Yield <> CAST(
        100.0 * s.Dividend / NULLIF(f.ClosePrice, 0)
        AS NUMERIC(5,2)
   );

-- Verify source and target row counts for the latest loaded batch
DECLARE @LatestBatch INT;

SELECT @LatestBatch = MAX(BatchID)
FROM dbo.FactMarketHistory;

IF @LatestBatch = 1
BEGIN
    SELECT
        'Historical market row count mismatch' AS Validation,
        ABS(
            (SELECT COUNT_BIG(*)
             FROM dbo.stg_DailyMarket_Historical)
            -
            (SELECT COUNT_BIG(*)
             FROM dbo.FactMarketHistory
             WHERE BatchID = 1)
        ) AS Violations;
END
ELSE IF @LatestBatch > 1
BEGIN
    SELECT
        'Incremental market row count mismatch' AS Validation,
        ABS(
            (SELECT COUNT_BIG(*)
             FROM dbo.stg_DailyMarket)
            -
            (SELECT COUNT_BIG(*)
             FROM dbo.FactMarketHistory
             WHERE BatchID = @LatestBatch)
        ) AS Violations;
END;

-- Display inserted row counts per batch
SELECT
    BatchID,
    COUNT_BIG(*) AS Records
FROM dbo.FactMarketHistory
GROUP BY BatchID
ORDER BY BatchID;