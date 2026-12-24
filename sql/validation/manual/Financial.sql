SELECT
    'Invalid company surrogate keys' AS Validation,
    COUNT_BIG(*) AS Violations
FROM dbo.Financial AS f
LEFT JOIN dbo.DimCompany AS c
    ON f.SK_CompanyID = c.SK_CompanyID
WHERE c.SK_CompanyID IS NULL

UNION ALL

SELECT
    'Duplicate company quarterly reports',
    COUNT_BIG(*)
FROM (
    SELECT
        c.CompanyID,
        f.FI_YEAR,
        f.FI_QTR
    FROM dbo.Financial AS f
    JOIN dbo.DimCompany AS c
        ON f.SK_CompanyID = c.SK_CompanyID
    GROUP BY c.CompanyID, f.FI_YEAR, f.FI_QTR
    HAVING COUNT(*) > 1
) AS Duplicates

UNION ALL

SELECT
    'Invalid financial quarter',
    COUNT_BIG(*)
FROM dbo.Financial
WHERE FI_QTR NOT BETWEEN 1 AND 4;

-- Source-dependent checks
IF EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_FIN)
BEGIN
    SELECT
        'Financial row count mismatch' AS Validation,
        ABS(
            (SELECT COUNT_BIG(*) FROM dbo.stg_FINWIRE_FIN)
            -
            (SELECT COUNT_BIG(*) FROM dbo.Financial)
        ) AS Violations;

    SELECT
        'Missing historically correct financial reports' AS Validation,
        COUNT_BIG(*) AS Violations
    FROM dbo.stg_FINWIRE_FIN AS src
    WHERE NOT EXISTS (
        SELECT 1
        FROM dbo.Financial AS f
        JOIN dbo.DimCompany AS c
            ON f.SK_CompanyID = c.SK_CompanyID
        WHERE (
            c.CompanyID = TRY_CONVERT(
                NUMERIC(11,0), src.CoNameOrCIK
            )
            OR (
                TRY_CONVERT(NUMERIC(11,0), src.CoNameOrCIK) IS NULL
                AND c.Name COLLATE Latin1_General_100_BIN2 =
                    src.CoNameOrCIK COLLATE Latin1_General_100_BIN2
            )
        )
        AND CONVERT(DATE, LEFT(src.PTS, 8), 112) >= c.EffectiveDate
        AND CONVERT(DATE, LEFT(src.PTS, 8), 112) < c.EndDate
        AND f.FI_YEAR = CAST(src.[Year] AS NUMERIC(4,0))
        AND f.FI_QTR = CAST(src.Quarter AS NUMERIC(1,0))
        AND f.FI_REVENUE = CAST(src.Revenue AS NUMERIC(15,2))
        AND f.FI_NET_EARN = CAST(src.Earnings AS NUMERIC(15,2))
        AND f.FI_BASIC_EPS = CAST(src.EPS AS NUMERIC(10,2))
    );
END;