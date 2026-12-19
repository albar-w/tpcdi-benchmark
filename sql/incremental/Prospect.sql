-- Compare the current dbo.stg_Prospect snapshot and recalculate IsCustomer.

DECLARE @RowsWritten BIGINT, @SourceRows BIGINT, @InsertedRows BIGINT, @UpdatedRows BIGINT;
DECLARE @MessageData VARCHAR(20);

DECLARE @BatchDate DATE = CONVERT(DATE, SESSION_CONTEXT(N'BatchDate'), 23);
DECLARE @BatchID NUMERIC(5,0) = CONVERT(NUMERIC(5,0), SESSION_CONTEXT(N'BatchID'));
DECLARE @SK_DateID NUMERIC(11,0) = (SELECT SK_DateID FROM dbo.DimDate WHERE DateValue = @BatchDate);

IF @SK_DateID IS NULL OR @BatchID IS NULL
    THROW 50020, 'Prospect requires a batch ID and a batch date in DimDate.', 1;

-- Prepare the same typed values for updates and inserts.
SELECT
    AgencyID,
    CAST(0 AS BIT) AS InputChanged,
    CASE
        WHEN EXISTS (
            SELECT 1
            FROM dbo.DimCustomer AS d
            WHERE d.IsCurrent = 1
              AND d.Status = 'ACTIVE'
              AND UPPER(p.LastName) = UPPER(d.LastName)
              AND UPPER(p.FirstName) = UPPER(d.FirstName)
              AND UPPER(p.AddressLine1) = UPPER(d.AddressLine1)
              AND UPPER(p.AddressLine2) IS NOT DISTINCT FROM UPPER(d.AddressLine2)
              AND UPPER(p.PostalCode) = UPPER(d.PostalCode)
        )
        THEN 1
        ELSE 0
    END AS IsCustomer,
    LastName,
    FirstName,
    MiddleInitial,
    Gender,
    AddressLine1,
    AddressLine2,
    PostalCode,
    City,
    StateProv AS [State],
    Country,
    Phone,
    CAST(Income AS NUMERIC(9,0)) AS Income,
    CAST(NumberCars AS NUMERIC(2,0)) AS NumberCars,
    CAST(NumberChildren AS NUMERIC(2,0)) AS NumberChildren,
    MaritalStatus,
    CAST(Age AS NUMERIC(3,0)) AS Age,
    CAST(CreditRating AS NUMERIC(4,0)) AS CreditRating,
    OwnOrRentFlag,
    Employer,
    CAST(NumberCreditCards AS NUMERIC(2,0)) AS NumberCreditCards,
    CAST(NetWorth AS NUMERIC(12,0)) AS NetWorth,
    NULLIF(CONCAT_WS('+',
        CASE WHEN NetWorth > 1000000 OR Income > 200000 THEN 'HighValue' END,
        CASE WHEN NumberChildren > 3 OR NumberCreditCards > 5 THEN 'Expenses' END,
        CASE WHEN Age > 45 THEN 'Boomer' END,
        CASE WHEN Income < 50000 OR CreditRating < 600 OR NetWorth < 100000 THEN 'MoneyAlert' END,
        CASE WHEN NumberCars > 3 OR NumberCreditCards > 7 THEN 'Spender' END,
        CASE WHEN Age < 25 AND NetWorth > 1000000 THEN 'Inherited' END
    ), '') AS MarketingNameplate
INTO #ProspectBatch
FROM dbo.stg_Prospect AS p;

SET @SourceRows = @@ROWCOUNT;

-- EXCEPT treats two NULLs as equal. Compare only attributes supplied by the agency.
UPDATE p
SET InputChanged = 1
FROM #ProspectBatch AS p
INNER JOIN dbo.Prospect AS target ON target.AgencyID = p.AgencyID
WHERE EXISTS (
    SELECT p.LastName, p.FirstName, p.MiddleInitial, p.Gender,
           p.AddressLine1, p.AddressLine2, p.PostalCode, p.City,
           p.[State], p.Country, p.Phone, p.Income,
           p.NumberCars, p.NumberChildren, p.MaritalStatus, p.Age,
           p.CreditRating, p.OwnOrRentFlag, p.Employer, p.NumberCreditCards,
           p.NetWorth
    EXCEPT
    SELECT target.LastName, target.FirstName, target.MiddleInitial, target.Gender,
           target.AddressLine1, target.AddressLine2, target.PostalCode, target.City,
           target.[State], target.Country, target.Phone, target.Income,
           target.NumberCars, target.NumberChildren, target.MaritalStatus, target.Age,
           target.CreditRating, target.OwnOrRentFlag, target.Employer, target.NumberCreditCards,
           target.NetWorth
);

SET @UpdatedRows = @@ROWCOUNT;

-- Every appearance refreshes the record date, even if only IsCustomer changed.
UPDATE target
SET SK_RecordDateID = @SK_DateID,
    SK_UpdateDateID = CASE WHEN p.InputChanged = 1 THEN @SK_DateID ELSE target.SK_UpdateDateID END,
    BatchID = @BatchID,
    IsCustomer = p.IsCustomer,
    LastName = p.LastName,
    FirstName = p.FirstName,
    MiddleInitial = p.MiddleInitial,
    Gender = p.Gender,
    AddressLine1 = p.AddressLine1,
    AddressLine2 = p.AddressLine2,
    PostalCode = p.PostalCode,
    City = p.City,
    [State] = p.[State],
    Country = p.Country,
    Phone = p.Phone,
    Income = p.Income,
    NumberCars = p.NumberCars,
    NumberChildren = p.NumberChildren,
    MaritalStatus = p.MaritalStatus,
    Age = p.Age,
    CreditRating = p.CreditRating,
    OwnOrRentFlag = p.OwnOrRentFlag,
    Employer = p.Employer,
    NumberCreditCards = p.NumberCreditCards,
    NetWorth = p.NetWorth,
    MarketingNameplate = p.MarketingNameplate
FROM dbo.Prospect AS target
INNER JOIN #ProspectBatch AS p ON p.AgencyID = target.AgencyID;

SET @RowsWritten = @@ROWCOUNT;

INSERT INTO dbo.Prospect (
    AgencyID,
    SK_RecordDateID,
    SK_UpdateDateID,
    BatchID,
    IsCustomer,
    LastName,
    FirstName,
    MiddleInitial,
    Gender,
    AddressLine1,
    AddressLine2,
    PostalCode,
    City,
    [State],
    Country,
    Phone,
    Income,
    NumberCars,
    NumberChildren,
    MaritalStatus,
    Age,
    CreditRating,
    OwnOrRentFlag,
    Employer,
    NumberCreditCards,
    NetWorth,
    MarketingNameplate
)
SELECT
    p.AgencyID,
    @SK_DateID,
    @SK_DateID,
    @BatchID,
    p.IsCustomer,
    p.LastName,
    p.FirstName,
    p.MiddleInitial,
    p.Gender,
    p.AddressLine1,
    p.AddressLine2,
    p.PostalCode,
    p.City,
    p.[State],
    p.Country,
    p.Phone,
    p.Income,
    p.NumberCars,
    p.NumberChildren,
    p.MaritalStatus,
    p.Age,
    p.CreditRating,
    p.OwnOrRentFlag,
    p.Employer,
    p.NumberCreditCards,
    p.NetWorth,
    p.MarketingNameplate
FROM #ProspectBatch AS p
WHERE NOT EXISTS (
    SELECT 1
    FROM dbo.Prospect AS existing
    WHERE existing.AgencyID = p.AgencyID
);

SET @InsertedRows = @@ROWCOUNT;
SET @RowsWritten = @RowsWritten + @InsertedRows;
DROP TABLE #ProspectBatch;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;

-- TPC-DI 4.6.14.2 counts changed input separately from physical writes.
SET @MessageData = CONVERT(VARCHAR(20), @SourceRows);
EXEC dbo.sp_LogMessage @MessageSource = 'Prospect', @MessageType = 'Status',
    @MessageText = 'Source rows', @MessageData = @MessageData;

SET @MessageData = CONVERT(VARCHAR(20), @InsertedRows);
EXEC dbo.sp_LogMessage @MessageSource = 'Prospect', @MessageType = 'Status',
    @MessageText = 'Inserted rows', @MessageData = @MessageData;

SET @MessageData = CONVERT(VARCHAR(20), @UpdatedRows);
EXEC dbo.sp_LogMessage @MessageSource = 'Prospect', @MessageType = 'Status',
    @MessageText = 'Updated rows', @MessageData = @MessageData;
