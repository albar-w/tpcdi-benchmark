DECLARE @BatchID NUMERIC(5,0) =
    CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));

DECLARE @RowCount BIGINT;

-- Valid S&P credit ratings
DECLARE @ValidRatings TABLE (
    Rating VARCHAR(4) COLLATE Latin1_General_100_BIN2 PRIMARY KEY,
    IsLowGrade BIT NOT NULL
);

INSERT INTO @ValidRatings (Rating, IsLowGrade)
VALUES
    ('AAA', 0),
    ('AA+', 0), ('AA', 0), ('AA-', 0),
    ('A+', 0),  ('A', 0),  ('A-', 0),
    ('BBB+', 0), ('BBB', 0), ('BBB-', 0),
    ('BB+', 1), ('BB', 1), ('BB-', 1),
    ('B+', 1),  ('B', 1),  ('B-', 1),
    ('CCC+', 1), ('CCC', 1), ('CCC-', 1),
    ('CC', 1), ('C', 1), ('D', 1);

-- Step 1: Convert source data types
;WITH SourceData AS (
    SELECT
        CAST(CIK AS NUMERIC(11,0)) AS CompanyID,
        PTS,
        SourceSequence,
        CONVERT(DATE, LEFT(PTS, 8), 112) AS EffectiveDate,
        CompanyName,
        Status,
        IndustryID,
        SPrating,
        CONVERT(DATE, FoundingDate, 112) AS FoundingDate,
        AddrLine1,
        AddrLine2,
        PostalCode,
        City,
        StateProvince,
        Country,
        CEOname,
        Description
    FROM dbo.stg_FINWIRE_CMP
),

-- Step 2: Rank records within each company and day
DailyRanked AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY CompanyID, EffectiveDate
            ORDER BY PTS DESC, SourceSequence DESC
        ) AS DailyRank
FROM SourceData
),

-- Step 3: Keep the latest record per company per day
DailyRecords AS (
    SELECT *
    FROM DailyRanked
    WHERE DailyRank = 1
)

-- Step 4: Materialize numbered records
SELECT *,
    ROW_NUMBER() OVER (
        PARTITION BY CompanyID
        ORDER BY EffectiveDate
    ) AS VersionNumber
INTO #CompanyNumbered
FROM DailyRecords;

CREATE UNIQUE CLUSTERED INDEX IX_CompanyNumbered
ON #CompanyNumbered (CompanyID, VersionNumber);

-- Step 5: Keep only new or changed company records
;WITH ChangedRecords AS (
    SELECT CurrentRecord.*
    FROM #CompanyNumbered AS CurrentRecord

    LEFT JOIN #CompanyNumbered AS PreviousRecord
        ON CurrentRecord.CompanyID = PreviousRecord.CompanyID
        AND CurrentRecord.VersionNumber =
            PreviousRecord.VersionNumber + 1

    WHERE PreviousRecord.VersionNumber IS NULL
       OR EXISTS (
    SELECT
        CurrentRecord.CompanyName COLLATE Latin1_General_100_BIN2,
        CurrentRecord.Status COLLATE Latin1_General_100_BIN2,
        CurrentRecord.IndustryID COLLATE Latin1_General_100_BIN2,
        CurrentRecord.SPrating COLLATE Latin1_General_100_BIN2,
        CurrentRecord.FoundingDate,
        CurrentRecord.AddrLine1 COLLATE Latin1_General_100_BIN2,
        CurrentRecord.AddrLine2 COLLATE Latin1_General_100_BIN2,
        CurrentRecord.PostalCode COLLATE Latin1_General_100_BIN2,
        CurrentRecord.City COLLATE Latin1_General_100_BIN2,
        CurrentRecord.StateProvince COLLATE Latin1_General_100_BIN2,
        CurrentRecord.Country COLLATE Latin1_General_100_BIN2,
        CurrentRecord.CEOname COLLATE Latin1_General_100_BIN2,
        CurrentRecord.Description COLLATE Latin1_General_100_BIN2

    EXCEPT

    SELECT
        PreviousRecord.CompanyName COLLATE Latin1_General_100_BIN2,
        PreviousRecord.Status COLLATE Latin1_General_100_BIN2,
        PreviousRecord.IndustryID COLLATE Latin1_General_100_BIN2,
        PreviousRecord.SPrating COLLATE Latin1_General_100_BIN2,
        PreviousRecord.FoundingDate,
        PreviousRecord.AddrLine1 COLLATE Latin1_General_100_BIN2,
        PreviousRecord.AddrLine2 COLLATE Latin1_General_100_BIN2,
        PreviousRecord.PostalCode COLLATE Latin1_General_100_BIN2,
        PreviousRecord.City COLLATE Latin1_General_100_BIN2,
        PreviousRecord.StateProvince COLLATE Latin1_General_100_BIN2,
        PreviousRecord.Country COLLATE Latin1_General_100_BIN2,
        PreviousRecord.CEOname COLLATE Latin1_General_100_BIN2,
        PreviousRecord.Description COLLATE Latin1_General_100_BIN2
    )
),

-- Step 6: Calculate historical validity intervals
CompanyHistory AS (
    SELECT *,
        LEAD(
            EffectiveDate,
            1,
            CAST('9999-12-31' AS DATE)
        ) OVER (
            PARTITION BY CompanyID
            ORDER BY EffectiveDate
        ) AS EndDate
    FROM ChangedRecords
)

-- Step 7: Insert historical company versions
INSERT INTO dbo.DimCompany (
    CompanyID,
    Status,
    Name,
    Industry,
    SPrating,
    isLowGrade,
    CEO,
    AddressLine1,
    AddressLine2,
    PostalCode,
    City,
    StateProv,
    Country,
    Description,
    FoundingDate,
    IsCurrent,
    BatchID,
    EffectiveDate,
    EndDate
)
SELECT
    c.CompanyID,
    s.ST_NAME,
    c.CompanyName,
    i.IN_NAME,
    r.Rating,
    r.IsLowGrade,
    c.CEOname,
    c.AddrLine1,
    c.AddrLine2,
    c.PostalCode,
    c.City,
    c.StateProvince,
    c.Country,
    c.Description,
    c.FoundingDate,
    CASE
        WHEN c.EndDate = '9999-12-31' THEN 1
        ELSE 0
    END,
    @BatchID,
    c.EffectiveDate,
    c.EndDate
FROM CompanyHistory AS c

LEFT JOIN dbo.StatusType AS s
    ON c.Status = s.ST_ID

LEFT JOIN dbo.Industry AS i
    ON c.IndustryID = i.IN_ID

LEFT JOIN @ValidRatings AS r
    ON c.SPrating COLLATE Latin1_General_100_BIN2 = r.Rating;

-- Capture the number of inserted company versions
SET @RowCount = @@ROWCOUNT;
DROP TABLE #CompanyNumbered;

-- Step 8: Log invalid S&P ratings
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
    'DimCompany',
    'Invalid SPRating',
    'Alert',
    CONCAT(
        'CO_ID = ',
        CAST(c.CIK AS NUMERIC(11,0)),
        ', CO_SP_RATE = ',
        c.SPrating
    )
FROM dbo.stg_FINWIRE_CMP AS c
LEFT JOIN @ValidRatings AS r
    ON c.SPrating COLLATE Latin1_General_100_BIN2 = r.Rating
WHERE r.Rating IS NULL;

-- Step 9: Report inserted dimension rows
EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;