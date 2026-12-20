DECLARE @RowCount BIGINT;
DECLARE @SourceCount BIGINT;

SELECT @SourceCount = COUNT_BIG(*)
FROM dbo.stg_FINWIRE_FIN;

-- Step 1: Convert source data types
;WITH SourceData AS (
    SELECT
        CONVERT(DATE, LEFT(PTS, 8), 112) AS PublicationDate,

        CAST([Year] AS NUMERIC(4,0)) AS FI_YEAR,
        CAST(Quarter AS NUMERIC(1,0)) AS FI_QTR,

        CONVERT(DATE, QtrStartDate, 112) AS FI_QTR_START_DATE,

        CAST(Revenue AS NUMERIC(15,2)) AS FI_REVENUE,
        CAST(Earnings AS NUMERIC(15,2)) AS FI_NET_EARN,

        CAST(EPS AS NUMERIC(10,2)) AS FI_BASIC_EPS,
        CAST(DilutedEPS AS NUMERIC(10,2)) AS FI_DILUT_EPS,

        CAST(Margin AS NUMERIC(10,2)) AS FI_MARGIN,

        CAST(Inventory AS NUMERIC(15,2)) AS FI_INVENTORY,
        CAST(Assets AS NUMERIC(15,2)) AS FI_ASSETS,
        CAST(Liabilities AS NUMERIC(15,2)) AS FI_LIABILITY,

        CAST(ShOut AS NUMERIC(12,0)) AS FI_OUT_BASIC,
        CAST(DilutedShOut AS NUMERIC(12,0)) AS FI_OUT_DILUT,

        CoNameOrCIK,

        CASE
            WHEN CoNameOrCIK COLLATE Latin1_General_100_BIN2
                 NOT LIKE '%[^0-9]%'
            THEN TRY_CONVERT(NUMERIC(11,0), CoNameOrCIK)
            ELSE NULL
        END AS CompanyCIK

    FROM dbo.stg_FINWIRE_FIN
)

-- Step 2: Resolve the historical company version
-- and insert the quarterly financial report
INSERT INTO dbo.Financial (
    SK_CompanyID,
    FI_YEAR,
    FI_QTR,
    FI_QTR_START_DATE,
    FI_REVENUE,
    FI_NET_EARN,
    FI_BASIC_EPS,
    FI_DILUT_EPS,
    FI_MARGIN,
    FI_INVENTORY,
    FI_ASSETS,
    FI_LIABILITY,
    FI_OUT_BASIC,
    FI_OUT_DILUT
)
SELECT
    COALESCE(c_id.SK_CompanyID, c_name.SK_CompanyID),
    f.FI_YEAR,
    f.FI_QTR,
    f.FI_QTR_START_DATE,
    f.FI_REVENUE,
    f.FI_NET_EARN,
    f.FI_BASIC_EPS,
    f.FI_DILUT_EPS,
    f.FI_MARGIN,
    f.FI_INVENTORY,
    f.FI_ASSETS,
    f.FI_LIABILITY,
    f.FI_OUT_BASIC,
    f.FI_OUT_DILUT

FROM SourceData AS f

LEFT JOIN dbo.DimCompany AS c_id
    ON f.CompanyCIK IS NOT NULL
    AND c_id.CompanyID = f.CompanyCIK
    AND f.PublicationDate >= c_id.EffectiveDate
    AND f.PublicationDate < c_id.EndDate

LEFT JOIN dbo.DimCompany AS c_name
    ON f.CompanyCIK IS NULL
    AND f.CoNameOrCIK COLLATE Latin1_General_100_BIN2 =
        c_name.Name COLLATE Latin1_General_100_BIN2
    AND f.PublicationDate >= c_name.EffectiveDate
    AND f.PublicationDate < c_name.EndDate;

-- Step 3: Capture the inserted row count
SET @RowCount = @@ROWCOUNT;

-- Each FIN record must resolve to exactly one company
IF @RowCount <> @SourceCount
    THROW 50009, 'Financial source and target row counts do not match.', 1;

-- Step 4: Report inserted financial records
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;