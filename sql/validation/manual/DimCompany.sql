;WITH History AS (
    SELECT *,
        LEAD(
            EffectiveDate,
            1,
            CAST('9999-12-31' AS DATE)
        ) OVER (
            PARTITION BY CompanyID
            ORDER BY EffectiveDate
        ) AS ExpectedEndDate
    FROM dbo.DimCompany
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
    SELECT CompanyID, EffectiveDate
    FROM dbo.DimCompany
    GROUP BY CompanyID, EffectiveDate
    HAVING COUNT(*) > 1
) AS Duplicates

UNION ALL

SELECT
    'Incorrect number of current versions',
    COUNT_BIG(*)
FROM (
    SELECT CompanyID
    FROM dbo.DimCompany
    GROUP BY CompanyID
    HAVING SUM(CAST(IsCurrent AS INT)) <> 1
) AS InvalidCompanies

UNION ALL

SELECT
    'Incorrect current indicators',
    COUNT_BIG(*)
FROM dbo.DimCompany
WHERE IsCurrent <>
    CASE WHEN EndDate = '9999-12-31' THEN 1 ELSE 0 END

UNION ALL

SELECT
    'Invalid credit rating or grade',
    COUNT_BIG(*)
FROM dbo.DimCompany
WHERE
    (SPrating IS NULL AND isLowGrade IS NOT NULL)
    OR
    (
        SPrating IS NOT NULL
        AND (
            isLowGrade IS NULL
            OR SPrating COLLATE Latin1_General_100_BIN2 NOT IN (
                'AAA',
                'AA+', 'AA', 'AA-',
                'A+', 'A', 'A-',
                'BBB+', 'BBB', 'BBB-',
                'BB+', 'BB', 'BB-',
                'B+', 'B', 'B-',
                'CCC+', 'CCC', 'CCC-',
                'CC', 'C', 'D'
            )
            OR isLowGrade <>
                CASE
                    WHEN SPrating LIKE 'A%'
                      OR SPrating LIKE 'BBB%' THEN 0
                    ELSE 1
                END
        )
    );

-- Source-dependent checks, when historical staging is available
IF EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_CMP)
BEGIN
    SELECT
        'Unique company count mismatch' AS Validation,
        ABS(
            (SELECT COUNT_BIG(DISTINCT CIK)
             FROM dbo.stg_FINWIRE_CMP)
            -
            (SELECT COUNT_BIG(DISTINCT CompanyID)
             FROM dbo.DimCompany)
        ) AS Violations;
END;