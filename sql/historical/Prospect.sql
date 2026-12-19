-- Load dbo.stg_Prospect and match current customers case-insensitively.

/*
in the staging:
CREATE TABLE dbo.stg_Prospect (
    AgencyID varchar(30), LastName varchar(30), FirstName varchar(30), MiddleInitial varchar(1),
    Gender varchar(1), AddressLine1 varchar(80), AddressLine2 varchar(80), PostalCode varchar(12),
    City varchar(25), StateProv varchar(20), Country varchar(24), Phone varchar(30),
    Income varchar(20), NumberCars varchar(20), NumberChildren varchar(20), MaritalStatus varchar(1),
    Age varchar(20), CreditRating varchar(20), OwnOrRentFlag varchar(1), Employer varchar(30),
    NumberCreditCards varchar(20), NetWorth varchar(20)
);

in the schema:
CREATE TABLE dbo.Prospect (
    AgencyID           CHAR(30)      NOT NULL,
    SK_RecordDateID    NUMERIC(11,0) NOT NULL,
    SK_UpdateDateID    NUMERIC(11,0) NOT NULL,
    BatchID            NUMERIC(5,0)  NOT NULL,
    IsCustomer         BIT           NOT NULL,
    LastName           CHAR(30)      NOT NULL,
    FirstName          CHAR(30)      NOT NULL,
    MiddleInitial      CHAR(1)       NULL,
    Gender             CHAR(1)       NULL,
    AddressLine1       CHAR(80)      NULL,
    AddressLine2       CHAR(80)      NULL,
    PostalCode         CHAR(12)      NULL,
    City               CHAR(25)      NOT NULL,
    [State]            CHAR(20)      NOT NULL,
    Country            CHAR(24)      NULL,
    Phone              CHAR(30)      NULL,
    Income             NUMERIC(9,0)  NULL,
    NumberCars         NUMERIC(2,0)  NULL,
    NumberChildren     NUMERIC(2,0)  NULL,
    MaritalStatus      CHAR(1)       NULL,
    Age                NUMERIC(3,0)  NULL,
    CreditRating       NUMERIC(4,0)  NULL,
    OwnOrRentFlag      CHAR(1)       NULL,
    Employer           CHAR(30)      NULL,
    NumberCreditCards  NUMERIC(2,0)  NULL,
    NetWorth           NUMERIC(12,0) NULL,
    MarketingNameplate CHAR(100)     NULL
);
*/

DECLARE @RowsWritten BIGINT;

DECLARE @BatchDate DATE = CONVERT(DATE, SESSION_CONTEXT(N'BatchDate'), 23);
DECLARE @BatchID NUMERIC(5,0) = CONVERT(NUMERIC(5,0), SESSION_CONTEXT(N'BatchID'));
DECLARE @SK_DateID NUMERIC(11,0) = (SELECT SK_DateID FROM dbo.DimDate WHERE DateValue = @BatchDate);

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
    AgencyID,
    @SK_DateID,
    @SK_DateID,
    @BatchID,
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
    StateProv,
    Country,
    Phone,
    CAST(Income AS NUMERIC(9,0)),
    CAST(NumberCars AS NUMERIC(2,0)),
    CAST(NumberChildren AS NUMERIC(2,0)),
    MaritalStatus,
    CAST(Age AS NUMERIC(3,0)),
    CAST(CreditRating AS NUMERIC(4,0)),
    OwnOrRentFlag,
    Employer,
    CAST(NumberCreditCards AS NUMERIC(2,0)),
    CAST(NetWorth AS NUMERIC(12,0)),
    NULLIF(CONCAT_WS('+',
        CASE WHEN NetWorth > 1000000 OR Income > 200000 THEN 'HighValue' END,
        CASE WHEN NumberChildren > 3 OR NumberCreditCards > 5 THEN 'Expenses' END,
        CASE WHEN Age > 45 THEN 'Boomer' END,
        CASE WHEN Income < 50000 OR CreditRating < 600 OR NetWorth < 100000 THEN 'MoneyAlert' END,
        CASE WHEN NumberCars > 3 OR NumberCreditCards > 7 THEN 'Spender' END,
        CASE WHEN Age < 25 AND NetWorth > 1000000 THEN 'Inherited' END
    ), '') AS MarketingNameplate
FROM dbo.stg_Prospect AS p;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
