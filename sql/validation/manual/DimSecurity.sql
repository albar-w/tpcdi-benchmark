;WITH History AS (
    SELECT *,
        LEAD(
            EffectiveDate,
            1,
            CAST('9999-12-31' AS DATE)
        ) OVER (
            PARTITION BY Symbol
            ORDER BY EffectiveDate
        ) AS ExpectedEndDate
    FROM dbo.DimSecurity
)

SELECT
    'Invalid historical intervals' AS Validation,
    COUNT_BIG(*) AS Violations
FROM History
WHERE EndDate <> ExpectedEndDate
   OR EndDate <= EffectiveDate

UNION ALL

SELECT
    'Duplicate daily versions',
    COUNT_BIG(*)
FROM (
    SELECT Symbol, EffectiveDate
    FROM dbo.DimSecurity
    GROUP BY Symbol, EffectiveDate
    HAVING COUNT(*) > 1
) AS Duplicates

UNION ALL

SELECT
    'Incorrect number of current versions',
    COUNT_BIG(*)
FROM (
    SELECT Symbol
    FROM dbo.DimSecurity
    GROUP BY Symbol
    HAVING SUM(CAST(IsCurrent AS INT)) <> 1
) AS InvalidSecurities

UNION ALL

SELECT
    'Incorrect current indicators',
    COUNT_BIG(*)
FROM dbo.DimSecurity
WHERE IsCurrent <>
    CASE WHEN EndDate = '9999-12-31' THEN 1 ELSE 0 END

UNION ALL

SELECT
    'Invalid company surrogate keys',
    COUNT_BIG(*)
FROM dbo.DimSecurity AS s
LEFT JOIN dbo.DimCompany AS c
    ON s.SK_CompanyID = c.SK_CompanyID
WHERE c.SK_CompanyID IS NULL

UNION ALL

SELECT
    'Security outside company validity interval',
    COUNT_BIG(*)
FROM dbo.DimSecurity AS s
JOIN dbo.DimCompany AS c
    ON s.SK_CompanyID = c.SK_CompanyID
WHERE s.EffectiveDate < c.EffectiveDate
   OR s.EndDate > c.EndDate;

-- Source-dependent checks
IF EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_SEC)
BEGIN
    SELECT
        'Unique security count mismatch' AS Validation,
        ABS(
            (SELECT COUNT_BIG(DISTINCT Symbol)
             FROM dbo.stg_FINWIRE_SEC)
            -
            (SELECT COUNT_BIG(DISTINCT Symbol)
             FROM dbo.DimSecurity)
        ) AS Violations;
END;