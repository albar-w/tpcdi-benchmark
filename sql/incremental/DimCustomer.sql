/*Source:

CREATE TABLE dbo.stg_Customer (
  CDC_FLAG varchar(1), CDC_DSN varchar(20), C_ID varchar(20), C_TAX_ID varchar(20),
  C_ST_ID varchar(4), C_L_NAME varchar(30), C_F_NAME varchar(30), C_M_NAME varchar(1),
  C_GNDR varchar(1), C_TIER varchar(20), C_DOB varchar(10), C_ADLINE1 varchar(80),
  C_ADLINE2 varchar(80), C_ZIPCODE varchar(12), C_CITY varchar(25), C_STATE_PROV varchar(80),
  C_CTRY varchar(80), C_CTRY_1 varchar(3), C_AREA_1 varchar(3), C_LOCAL_1 varchar(10),
  C_EXT_1 varchar(5), C_CTRY_2 varchar(3), C_AREA_2 varchar(3), C_LOCAL_2 varchar(10),
  C_EXT_2 varchar(5), C_CTRY_3 varchar(3), C_AREA_3 varchar(3), C_LOCAL_3 varchar(10),
  C_EXT_3 varchar(5), C_EMAIL_1 varchar(50), C_EMAIL_2 varchar(50),
  C_LCL_TX_ID varchar(4), C_NAT_TX_ID varchar(4)
);
*/

/*Target: 

CREATE TABLE dbo.DimCustomer (
  SK_CustomerID       NUMERIC(11,0) IDENTITY(1,1) NOT NULL PRIMARY KEY,
  CustomerID          NUMERIC(11,0) NOT NULL,
  TaxID               CHAR(20)      NOT NULL,
  Status              CHAR(10)      NOT NULL,
  LastName            CHAR(30)      NOT NULL,
  FirstName           CHAR(30)      NOT NULL,
  MiddleInitial       CHAR(1)       NULL,
  Gender              CHAR(1)       NULL,
  Tier                NUMERIC(1,0)  NULL,
  DOB                 DATE          NOT NULL,
  AddressLine1        CHAR(80)      NOT NULL,
  AddressLine2        CHAR(80)      NULL,
  PostalCode          CHAR(12)      NOT NULL,
  City                CHAR(25)      NOT NULL,
  StateProv           CHAR(20)      NOT NULL,
  Country             CHAR(24)      NULL,
  Phone1              CHAR(30)      NULL,
  Phone2              CHAR(30)      NULL,
  Phone3              CHAR(30)      NULL,
  Email1              CHAR(50)      NULL,
  Email2              CHAR(50)      NULL,
  NationalTaxRateDesc CHAR(50)      NULL,
  NationalTaxRate     NUMERIC(6,5)  NULL,
  LocalTaxRateDesc    CHAR(50)      NULL,
  LocalTaxRate        NUMERIC(6,5)  NULL,
  AgencyID            CHAR(30)      NULL,
  CreditRating        NUMERIC(5,0)  NULL,
  NetWorth            NUMERIC(10,0) NULL,
  MarketingNameplate  CHAR(100)     NULL,
  IsCurrent           BIT           NOT NULL,
  BatchID             NUMERIC(5,0)  NOT NULL,
  EffectiveDate       DATE          NOT NULL,
  EndDate             DATE          NOT NULL
);
*/

/* Instructions:

DimCustomer data is obtained from the data file Customer.txt. The TaxRate, StatusType, and
Prospect tables will be referenced in the transformation. C_ID is the natural key for the
Customer data. Changes to DimCustomer are implemented in a history-tracking manner.

New Customer records in the input data are indicated by CDC_FLAG set to “I”. Existing
customer records are indicated by CDC_FLAG set to “U”.
Note: More than one update to the same Customer may occur during this phase (i.e. on the same
day) and should be handled as described in 4.4.1.5.

When populating fields of the DimCustomer table:
  - CustomerID, TaxID, LastName, FirstName, MiddleInitial, Tier, DOB, Email1 and Email2 are
    copied from C_ID, C_TAX_ID, C_L_NAME, C_F_NAME, C_M_NAME, C_TIER, C_DOB,
    C_EMAIL_1, C_EMAIL_2 respectively.
  - Gender is obtained from C_GNDR, which is uppercased. Values other than ‘M’ or ‘F’ are
    replaced with ‘U’.
  - AddressLine1, AddressLine2, PostalCode, City, StateProv, and Country are copied from
    C_ADLINE1, C_ADLINE2, C_ZIPCODE, C_CITY, C_STATE_PROV, and C_CTRY.
  - Status is copied from ST_NAME of the StatusType table by matching C_ST_ID with ST_ID
    of the StatusType table.
  - Phone1, Phone2 and Phone3 are created by concatenating fields. For each n in {1, 2, 3}:
    - If C_CTRY_n, C_AREA_n and C_LOCAL_n are not null, Phonen is:
      '+' + C_CTRY_n + ' (' + C_AREA_n + ') ' + C_LOCAL_n
    - If C_CTRY_n is null while C_AREA_n and C_LOCAL_n are not null, Phonen is:
      '(' + C_AREA_n + ') ' + C_LOCAL_n
      TPC Benchmark™ DI - Standard Specification, Revision 1.1.0 Page 73 of 117
    - If C_AREA_n is null while C_LOCAL_n is not null, Phonen is:
      C_LOCAL_n
    - If any of the above rules has been applied and C_EXT_n is not null, Phonen is:
      Phonen + C_EXT_n
    - If none of the above rules has been applied, Phonen is null
  - NationalTaxRateDesc and NationalTaxRate are copied from TX_NAME and TX_RATE
    respectively by matching C_NAT_TX_ID with TX_ID.
  - LocalTaxRateDesc and LocalTaxRate are copied from TX_NAME and TX_RATE respectively
    by matching C_LCL_TX_ID with TX_ID.
  - AgencyID, CreditRating, NetWorth, MarketingNameplate: If demographic data for this
    customer has been present in the Prospect file for this DI batch or for any previous batch,
    the latest AgencyID, CreditRating and NetWorth values will be copied to DimCustomer
    and the MarketingNameplate will be set according to the latest values using the same
    process defined for the data warehouse Prospect table. A Prospect record is deemed to
    match a DimCustomer record if the FirstName, LastName, AddressLine1, AddressLine2
    and PostalCode fields all match the corresponding fields in DimCustomer when uppercased. 
    The IsCustomer field in the Prospect table needs to be updated to reflect the
    current state for the corresponding prospect record, as defined in Clause 4.6.14
  - IsCurrent, EffectiveDate, and EndDate are set as described in section 4.4.1.
  - BatchID is set as described in section 4.4.2.

A record will be reported in the DImessages table if a customer’s Tier is not one of the valid
values (1,2,3). The MessageSource is “DimCustomer”, the MessageType is “Alert” and the
MessageText is “Invalid customer tier”. The MessageData field is “C_ID = ” followed by the
key value of the record, then “, C_TIER = ” and the C_TIER value.

A record will be reported in the DImessages table if a customer’s DOB is invalid. A customer’s
DOB is invalid if DOB < Batch Date – 100 years or DOB > Batch Date (customer over 100 years
old or born in the future). The MessageSource is “DimCustomer”, the MessageType is “Alert”
and the MessageText is “DOB out of range”. The MessageData field is “C_ID = ” followed by
the key value of the record, then “, C_DOB = ” and the C_DOB value.
*/

DECLARE @BatchID NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE = CAST(SESSION_CONTEXT(N'BatchDate') AS DATE);
DECLARE @RowCount INT;

-- Report isues to DUmessages
INSERT INTO dbo.DImessages (MessageDateAndTime, BatchID, MessageSource, MessageText, MessageType, MessageData)
SELECT
    SYSDATETIME(),
    @BatchID,
    'DimCustomer',
    'Invalid customer tier',
    'Alert',
    'C_ID = ' + CAST(c.C_ID AS VARCHAR(20)) + ', C_TIER = ' + COALESCE(CAST(c.C_TIER AS VARCHAR(10)), 'NULL')
FROM dbo.stg_Customer AS c
WHERE c.C_TIER IS NULL OR c.C_TIER NOT IN (1, 2, 3);

INSERT INTO dbo.DImessages (MessageDateAndTime, BatchID, MessageSource, MessageText, MessageType, MessageData)
SELECT
    SYSDATETIME(),
    @BatchID,
    'DimCustomer',
    'DOB out of range',
    'Alert',
    'C_ID = ' + CAST(c.C_ID AS VARCHAR(20)) + ', C_DOB = ' + COALESCE(CONVERT(VARCHAR(10), c.C_DOB, 120), 'NULL')
FROM dbo.stg_Customer AS c
WHERE c.C_DOB < DATEADD(YEAR, -100, @BatchDate)
   OR c.C_DOB > @BatchDate;

DROP TABLE IF EXISTS #StagedCustomers; -- in case previous execution left it polluted

-- Compute new rows being inserted into temp table
WITH inv_sorted_daily_snapshots AS (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY C_ID
      ORDER BY CDC_DSN DESC -- The sequence number
    ) AS rn
  FROM dbo.stg_Customer
), last_daily_snapshot AS (
  SELECT *
  FROM inv_sorted_daily_snapshots
  WHERE rn = 1
)
SELECT
  c.C_ID AS CustomerID,
  c.C_TAX_ID AS TaxID,
  c.C_L_NAME AS LastName,
  c.C_F_NAME AS FirstName,
  c.C_M_NAME AS MiddleInitial,
  c.C_TIER AS Tier,
  c.C_DOB AS DOB,
  c.C_EMAIL_1 AS Email1,
  c.C_EMAIL_2 AS Email2,
  CASE
    WHEN UPPER(c.C_GNDR) IN ('M', 'F') THEN UPPER(c.C_GNDR)
    ELSE 'U' -- Anything that is not M or F is set to U
  END AS Gender,
  c.C_ADLINE1 AS AddressLine1,
  c.C_ADLINE2 AS AddressLine2,
  c.C_ZIPCODE AS PostalCode,
  c.C_CITY AS City,
  c.C_STATE_PROV AS StateProv,
  c.C_CTRY AS Country,
  st.ST_NAME AS Status,
  -- Construct phone numbers following specifications instructions
  CASE
    WHEN c.C_CTRY_1 IS NOT NULL AND c.C_AREA_1 IS NOT NULL AND c.C_LOCAL_1 IS NOT NULL
      THEN '+' + c.C_CTRY_1 + ' (' + c.C_AREA_1 + ') ' + c.C_LOCAL_1 + COALESCE(c.C_EXT_1, '')
    WHEN c.C_CTRY_1 IS NULL AND c.C_AREA_1 IS NOT NULL AND c.C_LOCAL_1 IS NOT NULL
      THEN '(' + c.C_AREA_1 + ') ' + c.C_LOCAL_1 + COALESCE(c.C_EXT_1, '')
    WHEN c.C_AREA_1 IS NULL AND c.C_LOCAL_1 IS NOT NULL
      THEN c.C_LOCAL_1 + COALESCE(c.C_EXT_1, '')
    ELSE NULL
  END AS Phone1,
  CASE
    WHEN c.C_CTRY_2 IS NOT NULL AND c.C_AREA_2 IS NOT NULL AND c.C_LOCAL_2 IS NOT NULL
      THEN '+' + c.C_CTRY_2 + ' (' + c.C_AREA_2 + ') ' + c.C_LOCAL_2 + COALESCE(c.C_EXT_2, '')
    WHEN c.C_CTRY_2 IS NULL AND c.C_AREA_2 IS NOT NULL AND c.C_LOCAL_2 IS NOT NULL
      THEN '(' + c.C_AREA_2 + ') ' + c.C_LOCAL_2 + COALESCE(c.C_EXT_2, '')
    WHEN c.C_AREA_2 IS NULL AND c.C_LOCAL_2 IS NOT NULL
      THEN c.C_LOCAL_2 + COALESCE(c.C_EXT_2, '')
    ELSE NULL
  END AS Phone2,
  CASE
    WHEN c.C_CTRY_3 IS NOT NULL AND c.C_AREA_3 IS NOT NULL AND c.C_LOCAL_3 IS NOT NULL
      THEN '+' + c.C_CTRY_3 + ' (' + c.C_AREA_3 + ') ' + c.C_LOCAL_3 + COALESCE(c.C_EXT_3, '')
    WHEN c.C_CTRY_3 IS NULL AND c.C_AREA_3 IS NOT NULL AND c.C_LOCAL_3 IS NOT NULL
      THEN '(' + c.C_AREA_3 + ') ' + c.C_LOCAL_3 + COALESCE(c.C_EXT_3, '')
    WHEN c.C_AREA_3 IS NULL AND c.C_LOCAL_3 IS NOT NULL
      THEN c.C_LOCAL_3 + COALESCE(c.C_EXT_3, '')
    ELSE NULL
  END AS Phone3,
  nat.TX_NAME AS NationalTaxRateDesc,
  nat.TX_RATE AS NationalTaxRate,
  lcl.TX_NAME AS LocalTaxRateDesc,
  lcl.TX_RATE AS LocalTaxRate,
  p.AgencyID AS AgencyID,
  p.CreditRating AS CreditRating,
  p.NetWorth AS NetWorth,
  p.MarketingNameplate AS MarketingNameplate,
  1 AS IsCurrent,
  @BatchID AS BatchID,
  @BatchDate AS EffectiveDate,
  CAST('9999-12-31' AS DATE) AS EndDate -- Latest snapshot entry is current
INTO #StagedCustomers
FROM last_daily_snapshot c
LEFT JOIN dbo.StatusType st 
  ON c.C_ST_ID = st.ST_ID
LEFT JOIN dbo.TaxRate AS nat
  ON nat.TX_ID = c.C_NAT_TX_ID
LEFT JOIN dbo.TaxRate AS lcl
  ON lcl.TX_ID = c.C_LCL_TX_ID
LEFT JOIN dbo.Prospect AS p -- If prospect is present in batch it will have been processed already
  ON UPPER(p.LastName) = UPPER(c.C_L_NAME)
  AND UPPER(p.FirstName) = UPPER(c.C_F_NAME)
  AND UPPER(p.AddressLine1) = UPPER(c.C_ADLINE1)
  AND UPPER(COALESCE(p.AddressLine2, '')) = UPPER(COALESCE(c.C_ADLINE2, ''))
  AND UPPER(p.PostalCode) = UPPER(c.C_ZIPCODE);

-- Helpful index for the append step (not exists check) and expiring update.
CREATE UNIQUE CLUSTERED INDEX IX_StagedCustomers_CustomerID
  ON #StagedCustomers (CustomerID);

-- To track changes to existing customers without updates in this batch but that now have prospect info, we append:
INSERT INTO #StagedCustomers (
  CustomerID, TaxID, Status, LastName, FirstName, MiddleInitial,
  Gender, Tier, DOB, AddressLine1, AddressLine2, PostalCode,
  City, StateProv, Country, Phone1, Phone2, Phone3, Email1, Email2,
  NationalTaxRateDesc, NationalTaxRate, LocalTaxRateDesc, LocalTaxRate,
  AgencyID, CreditRating, NetWorth, MarketingNameplate,
  IsCurrent, BatchID, EffectiveDate, EndDate
)
SELECT
  c.CustomerID, c.TaxID, c.Status, c.LastName, c.FirstName, c.MiddleInitial,
  c.Gender, c.Tier, c.DOB, c.AddressLine1, c.AddressLine2, c.PostalCode,
  c.City, c.StateProv, c.Country, c.Phone1, c.Phone2, c.Phone3, c.Email1, c.Email2,
  c.NationalTaxRateDesc, c.NationalTaxRate, c.LocalTaxRateDesc, c.LocalTaxRate,
  p.AgencyID, p.CreditRating, p.NetWorth, p.MarketingNameplate,
  1 AS IsCurrent,
  @BatchID AS BatchID,
  @BatchDate AS EffectiveDate,
  CAST('9999-12-31' AS DATE) AS EndDate
FROM dbo.DimCustomer AS c
INNER JOIN dbo.Prospect AS p
  ON UPPER(p.LastName) = UPPER(c.LastName)
  AND UPPER(p.FirstName) = UPPER(c.FirstName)
  AND UPPER(p.AddressLine1) = UPPER(c.AddressLine1)
  AND UPPER(COALESCE(p.AddressLine2, '')) = UPPER(COALESCE(c.AddressLine2, ''))
  AND UPPER(p.PostalCode) = UPPER(c.PostalCode)
WHERE c.IsCurrent = 1
  AND NOT EXISTS ( -- Otherwise the update in Customerss.txt itself would be enough, this avoids duplicating rows
    SELECT 1
    FROM #StagedCustomers AS s
    WHERE s.CustomerID = c.CustomerID
  )
  AND EXISTS ( -- Only version if combination of demographic fields don't match (have changed)
    SELECT c.AgencyID, c.CreditRating, c.NetWorth, c.MarketingNameplate
    EXCEPT
    SELECT p.AgencyID, p.CreditRating, p.NetWorth, p.MarketingNameplate
  );

-- Expire changed customer entries, then insert new rows with changes.

UPDATE c
SET c.IsCurrent = 0, c.EndDate = @BatchDate
FROM dbo.DimCustomer AS c
INNER JOIN #StagedCustomers AS s
    ON s.CustomerID = c.CustomerID
WHERE c.IsCurrent = 1;

INSERT INTO dbo.DimCustomer ( 
  CustomerID, TaxID, Status, LastName, FirstName, MiddleInitial,
  Gender, Tier, DOB, AddressLine1, AddressLine2, PostalCode,
  City, StateProv, Country, Phone1, Phone2, Phone3, Email1, Email2,
  NationalTaxRateDesc, NationalTaxRate, LocalTaxRateDesc, LocalTaxRate,
  AgencyID, CreditRating, NetWorth, MarketingNameplate,
  IsCurrent, BatchID, EffectiveDate, EndDate
)
SELECT
  c.CustomerID, c.TaxID, c.Status, c.LastName, c.FirstName, c.MiddleInitial,
  c.Gender, c.Tier, c.DOB, c.AddressLine1, c.AddressLine2, c.PostalCode,
  c.City, c.StateProv, c.Country, c.Phone1, c.Phone2, c.Phone3, c.Email1, c.Email2,
  c.NationalTaxRateDesc, c.NationalTaxRate, c.LocalTaxRateDesc, c.LocalTaxRate,
  c.AgencyID, c.CreditRating, c.NetWorth, c.MarketingNameplate,
  c.IsCurrent, c.BatchID, c.EffectiveDate, c.EndDate
FROM #StagedCustomers c;

SET @RowCount = @@ROWCOUNT;

DROP TABLE IF EXISTS #StagedCustomers; -- clean up

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
