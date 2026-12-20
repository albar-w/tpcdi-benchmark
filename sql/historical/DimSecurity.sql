DECLARE @BatchID NUMERIC(5,0) =
    CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));

DECLARE @RowCount BIGINT;

-- Step 1: Convert source data types
;WITH SourceData AS (
    SELECT
        Symbol,
        PTS,
        SourceSequence,
        CONVERT(DATE, LEFT(PTS, 8), 112) AS EffectiveDate,
        IssueType AS Issue,
        Status AS StatusCode,
        Name,
        ExID AS ExchangeID,
        CAST(ShOut AS NUMERIC(12,0)) AS SharesOutstanding,
        CONVERT(DATE, FirstTradeDate, 112) AS FirstTrade,
        CONVERT(DATE, FirstTradeExchg, 112) AS FirstTradeOnExchange,
        CAST(Dividend AS NUMERIC(10,2)) AS Dividend,
        CoNameOrCIK,
        CASE
            WHEN CoNameOrCIK COLLATE Latin1_General_100_BIN2
                 NOT LIKE '%[^0-9]%'
            THEN TRY_CONVERT(NUMERIC(11,0), CoNameOrCIK)
            ELSE NULL
        END AS CompanyCIK
    FROM dbo.stg_FINWIRE_SEC
),

-- Step 2: Rank records within each security and day
DailyRanked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY Symbol, EffectiveDate
            ORDER BY PTS DESC, SourceSequence DESC
        ) AS DailyRank
    FROM SourceData
),

-- Step 3: Keep the latest security record per day
DailyRecords AS (
    SELECT *
    FROM DailyRanked
    WHERE DailyRank = 1
)

-- Step 4: Resolve company identifiers
SELECT
    s.Symbol,
    s.Issue,
    s.StatusCode,
    s.Name,
    s.ExchangeID,
    s.SharesOutstanding,
    s.FirstTrade,
    s.FirstTradeOnExchange,
    s.Dividend,
    s.EffectiveDate,
    COALESCE(c_id.CompanyID, c_name.CompanyID) AS CompanyID,
    COALESCE(c_id.SK_CompanyID, c_name.SK_CompanyID) AS ResolvedCompanySK
INTO #SecurityDaily
FROM DailyRecords AS s

LEFT JOIN dbo.DimCompany AS c_id
    ON s.CompanyCIK IS NOT NULL
    AND c_id.CompanyID = s.CompanyCIK
    AND s.EffectiveDate >= c_id.EffectiveDate
    AND s.EffectiveDate < c_id.EndDate

LEFT JOIN dbo.DimCompany AS c_name
    ON s.CompanyCIK IS NULL
    AND s.CoNameOrCIK COLLATE Latin1_General_100_BIN2 =
        c_name.Name COLLATE Latin1_General_100_BIN2
    AND s.EffectiveDate >= c_name.EffectiveDate
    AND s.EffectiveDate < c_name.EndDate;

-- Validate company lookups
IF EXISTS (
    SELECT Symbol, EffectiveDate
    FROM #SecurityDaily
    GROUP BY Symbol, EffectiveDate
    HAVING COUNT(ResolvedCompanySK) <> 1
)
    THROW 50008, 'Missing or ambiguous DimSecurity company reference.', 1;

-- Step 5: Establish security validity intervals
;WITH SecurityIntervals AS (
    SELECT *,
        LEAD(
            EffectiveDate,
            1,
            CAST('9999-12-31' AS DATE)
        ) OVER (
            PARTITION BY Symbol
            ORDER BY EffectiveDate
        ) AS SecurityEndDate
    FROM #SecurityDaily
),

-- Step 6: Intersect security intervals with company history
SecurityCompanyVersions AS (
    SELECT
        s.Symbol,
        s.Issue,
        s.StatusCode,
        s.Name,
        s.ExchangeID,
        c.SK_CompanyID,
        s.SharesOutstanding,
        s.FirstTrade,
        s.FirstTradeOnExchange,
        s.Dividend,

        CASE
            WHEN s.EffectiveDate > c.EffectiveDate
                THEN s.EffectiveDate
            ELSE c.EffectiveDate
        END AS EffectiveDate

    FROM SecurityIntervals AS s

    INNER JOIN dbo.DimCompany AS c
        ON s.CompanyID = c.CompanyID

        -- The two validity intervals must overlap
        AND s.EffectiveDate < c.EndDate
        AND c.EffectiveDate < s.SecurityEndDate
),

-- Step 7: Number versions chronologically
NumberedRecords AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY Symbol
            ORDER BY EffectiveDate
        ) AS VersionNumber
    FROM SecurityCompanyVersions
),

-- Step 8: Keep only new or changed security versions
ChangedRecords AS (
    SELECT CurrentRecord.*
    FROM NumberedRecords AS CurrentRecord

    LEFT JOIN NumberedRecords AS PreviousRecord
        ON CurrentRecord.Symbol = PreviousRecord.Symbol
        AND CurrentRecord.VersionNumber =
            PreviousRecord.VersionNumber + 1

    WHERE PreviousRecord.VersionNumber IS NULL
       OR EXISTS (
            SELECT
                CurrentRecord.Issue,
                CurrentRecord.StatusCode,
                CurrentRecord.Name COLLATE Latin1_General_100_BIN2,
                CurrentRecord.ExchangeID,
                CurrentRecord.SK_CompanyID,
                CurrentRecord.SharesOutstanding,
                CurrentRecord.FirstTrade,
                CurrentRecord.FirstTradeOnExchange,
                CurrentRecord.Dividend

            EXCEPT

            SELECT
                PreviousRecord.Issue,
                PreviousRecord.StatusCode,
                PreviousRecord.Name COLLATE Latin1_General_100_BIN2,
                PreviousRecord.ExchangeID,
                PreviousRecord.SK_CompanyID,
                PreviousRecord.SharesOutstanding,
                PreviousRecord.FirstTrade,
                PreviousRecord.FirstTradeOnExchange,
                PreviousRecord.Dividend
       )
),

-- Step 9: Calculate final validity intervals
SecurityHistory AS (
    SELECT *,
        LEAD(
            EffectiveDate,
            1,
            CAST('9999-12-31' AS DATE)
        ) OVER (
            PARTITION BY Symbol
            ORDER BY EffectiveDate
        ) AS EndDate
    FROM ChangedRecords
)

-- Step 10: Insert historical security versions
INSERT INTO dbo.DimSecurity (
    Symbol,
    Issue,
    Status,
    Name,
    ExchangeID,
    SK_CompanyID,
    SharesOutstanding,
    FirstTrade,
    FirstTradeOnExchange,
    Dividend,
    IsCurrent,
    BatchID,
    EffectiveDate,
    EndDate
)
SELECT
    s.Symbol,
    s.Issue,
    st.ST_NAME,
    s.Name,
    s.ExchangeID,
    s.SK_CompanyID,
    s.SharesOutstanding,
    s.FirstTrade,
    s.FirstTradeOnExchange,
    s.Dividend,
    CASE
        WHEN s.EndDate = '9999-12-31' THEN 1
        ELSE 0
    END,
    @BatchID,
    s.EffectiveDate,
    s.EndDate
FROM SecurityHistory AS s

LEFT JOIN dbo.StatusType AS st
    ON s.StatusCode = st.ST_ID;

-- Capture the inserted row count
SET @RowCount = @@ROWCOUNT;

DROP TABLE #SecurityDaily;

-- Report inserted dimension rows
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;