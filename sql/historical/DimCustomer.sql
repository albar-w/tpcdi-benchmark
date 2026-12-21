/* Source: 

CREATE TABLE dbo.stg_CustomerMgmt (
  ActionOrdinal int NOT NULL, ActionType varchar(16) NOT NULL,
  ActionTS datetime2(3) NOT NULL, ActionXml xml NOT NULL
);
*/

/* Target:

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

When populating fields of the DimCustomer table:
1. When ./@ActionType is ‘NEW’
  - CustomerID, TaxID, LastName, FirstName, MiddleInitial, Tier, DOB, Email1 and Email2 are
    copied from Customer/@C_ID, Customer/@C_TAX_ID, Customer/Name/C_L_NAME,
    Customer/Name/C_F_NAME, Customer/Name/C_M_NAME, Customer/@C_TIER,
    Customer/@C_DOB, Customer/ContactInfo/C_PRIM_EMAIL,
    Customer/ContactInfo/C_ALT_EMAIL, respectively.
  - Gender is obtained from Customer/@C_GNDR, and is uppercased. Values other than ‘M’
    or ‘F’ are replaced with ‘U’.
  - AddressLine1, AddressLine2, PostalCode, City, State_Prov, and Country are copied from
    Customer/Address/C_ADLINE1, Customer/Address/C_ADLINE2,
    Customer/Address/C_ZIPCODE, Customer/Address/C_CITY,
    Customer/Address/C_STATE_PROV, and Customer/Address/C_CTRY.
  - Status is set to ‘ACTIVE’.
  - Phone1, Phone2 and Phone3 are created by concatenating fields from the corresponding
    input data. The input data contains 3 contact phone number elements,
    Customer/ContactInfo/C_PHONE_1, Customer/ContactInfo/C_PHONE_2, and
    Customer/ContactInfo/C_PHONE_3, which correspond to Phone1, Phone2, and Phone3
    respectively. The transformation for each of the these fields is as follows:
  - For each Phonen, where n = {1,2,3}
    - If Customer/ContactInfo/C_PHONE_n/C_CTRY_CODE,
      Customer/ContactInfo/C_PHONE_n/C_AREA_CODE and
      Customer/ContactInfo/C_PHONE_n/C_LOCAL are not null, Phonen is:
'+' + Customer/ContactInfo/C_PHONE_n/C_CTRY_CODE + ' (' + Customer/ContactInfo/C_PHONE_n/C_AREA_CODE + ') ' + Customer/ContactInfo/C_PHONE_n/C_LOCAL
    - If Customer/ContactInfo/C_PHONE_n/C_CTRY_CODE is null while
      Customer/ContactInfo/C_PHONE_n/C_AREA_CODE and
      Customer/ContactInfo/C_PHONE_n/C_LOCAL are not null, Phonen is:
'(' + Customer/ContactInfo/C_PHONE_n/C_AREA + ') ' + Customer/ContactInfo/C_PHONE_n/C_LOCAL
    - If Customer/ContactInfo/C_PHONE_n/C_AREA_CODE is null while
      Customer/ContactInfo/C_PHONE_n/C_LOCAL is not null, Phonen is:
Customer/ContactInfo/C_PHONE_n/C_LOCAL
    - If any of the above rules has been applied and Customer/ContactInfo/C_PHONE_n/C_EXT
      is not null, Phonen is:
Phonen + Customer/ContactInfo/C_PHONE_n/C_EXT
    - If none of the above rules has been applied,
      Phonen is null
  - NationalTaxRateDesc and NationalTaxRate are copied from TX_NAME and TX_RATE
    respectively by matching Customer/TaxInfo/C_NAT_TX_ID with TX_ID. The match is
    guaranteed succeed.
  - LocalTaxRateDesc and LocalTaxRate are copied from TX_NAME and TX_RATE respectively
    by matching Customer/TaxInfo/C_LCL_TX_ID with TX_ID. The match is guaranteed to
    succeed.
  - AgencyID, CreditRating, NetWorth, MarketingNameplate: If demographic data for this
    customer is present in the Prospect file and there are no newer ‘UPDCUST’ or ‘INACT’
    records for this Customer/@C_ID, the AgencyID, CreditRating and NetWorth values will
    be copied to DimCustomer and the MarketingNameplate will be set according to the
    latest values using the same process defined for the data warehouse Prospect table. A
    Prospect record is deemed to match a DimCustomer record if the LastName, FirstName,
    AddressLine1, AddressLine2 and PostalCode fields all match the corresponding
    DimCustomer fields when upper-cased. If the demographic data for this customer is not
    present in the Prospect file or there are newer ‘UPDCUST’ or ‘INACT’ records for this
    customer, these fields should be set to NULL.
      > Rationale: Only current demographic information is available, and it corresponds to the Batch Date of the
      > Historical Load. It does not make sense to apply that information retroactively to older customer records. It
      > will only be applied to the latest version of the customer record.
2. When ./@ActionType is ‘UPDCUST’
  - Fields that exist in the Source Data should be transformed to the target fields as
    described above.
  - Fields that do not exist in the Source Data retain their values from the current record in
    DimCustomer.
  - AgencyID, CreditRating, NetWorth, MarketingNameplate: If demographic data for this
    customer is present in the Prospect file and there are no newer ‘UPDCUST’ or ‘INACT’
    records for this customer, these values should be obtained as described above. If the
    demographic data for this customer is not present in the Prospect file or there are newer
    ‘UPDCUST’ or ‘INACT’ records for this customer, these fields should be not be changed.
  - A history-tracking update to all current accounts for this customer in the DimAccount
    table is also required, as described in clause 4.4.1.6
3. When ./@ActionType is ‘INACT’
  - Status is set to ‘INACTIVE’
  - AgencyID, CreditRating, NetWorth, MarketingNameplate: If demographic data for this
    customer is present in the Prospect file, these values should be obtained as described
    above. If the demographic data for this customer is not present in the Prospect file these
    fields should be not be changed.
  - All current accounts for this customer must also be made inactive, as described in clause
    4.5.1.3 (when ActionType is ‘INACT’).
  
- IsCurrent, EffectiveDate, and EndDate are set as described in section 4.4.1 except that
    EffectiveDate is assigned the date value in the date portion of ./@ActionTS.
- BatchID is set as described in section 4.4.2
*/

DECLARE @BatchID NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE = CAST(SESSION_CONTEXT(N'BatchDate') AS DATE);
DECLARE @RowCount INT;

-- Create #temporary table to hold the customer actions events
DROP TABLE IF EXISTS #CustomerActions; -- in case previous execution left it polluted

WITH XMLNAMESPACES ('http://www.tpc.org/tpc-di' AS tpcdi)
SELECT
  m.ActionOrdinal,
  m.ActionType,
  m.ActionTS,
  CAST(m.ActionTS AS DATE) AS ActionDate,
  -- Attributes on /Action/Customer
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_ID)[1]', 'NUMERIC(11,0)') AS CustomerID,
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_TAX_ID)[1]', 'VARCHAR(20)') AS TaxID,
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_GNDR)[1]', 'VARCHAR(1)') AS GenderRaw,
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_TIER)[1]', 'VARCHAR(20)') AS TierRaw,
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_DOB)[1]', 'VARCHAR(10)') AS DOBRaw,
  -- Name (Has* flag for missing vs. empty on UPDCUST)
  m.ActionXml.exist('/tpcdi:Action/Customer/Name/C_L_NAME') AS HasLastName,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Name/C_L_NAME)[1]', 'VARCHAR(30)'), '') AS LastName,
  m.ActionXml.exist('/tpcdi:Action/Customer/Name/C_F_NAME') AS HasFirstName,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Name/C_F_NAME)[1]', 'VARCHAR(30)'), '') AS FirstName,
  m.ActionXml.exist('/tpcdi:Action/Customer/Name/C_M_NAME') AS HasMiddleInitial,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Name/C_M_NAME)[1]', 'VARCHAR(1)'), '')  AS MiddleInitial,
  -- Address
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_ADLINE1') AS HasAddressLine1,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_ADLINE1)[1]', 'VARCHAR(80)'), '') AS AddressLine1,
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_ADLINE2') AS HasAddressLine2,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_ADLINE2)[1]', 'VARCHAR(80)'), '') AS AddressLine2,
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_ZIPCODE') AS HasZipCode,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_ZIPCODE)[1]', 'VARCHAR(80)'), '') AS ZipCode,
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_CITY') AS HasCity,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_CITY)[1]', 'VARCHAR(80)'), '') AS City,
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_STATE_PROV') AS HasStateProv,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_STATE_PROV)[1]', 'VARCHAR(80)'), '') AS StateProv,
  m.ActionXml.exist('/tpcdi:Action/Customer/Address/C_CTRY') AS HasCountry,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/Address/C_CTRY)[1]', 'VARCHAR(80)'), '') AS Country,
  -- ContactInfo Emails
  m.ActionXml.exist('/tpcdi:Action/Customer/ContactInfo/C_PRIM_EMAIL') AS HasEmail1,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PRIM_EMAIL)[1]', 'VARCHAR(50)'), '') AS Email1,
  m.ActionXml.exist('/tpcdi:Action/Customer/ContactInfo/C_ALT_EMAIL') AS HasEmail2,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_ALT_EMAIL)[1]', 'VARCHAR(50)'), '') AS Email2,
  -- Phones 1, 2 and 3
  m.ActionXml.exist('/tpcdi:Action/Customer/ContactInfo/C_PHONE_1') AS HasPhone1,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_1/C_CTRY_CODE)[1]', 'VARCHAR(10)'), '') AS P1_Ctry,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_1/C_AREA_CODE)[1]', 'VARCHAR(10)'), '') AS P1_Area,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_1/C_LOCAL)[1]', 'VARCHAR(20)'), '') AS P1_Local,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_1/C_EXT)[1]', 'VARCHAR(10)'), '') AS P1_Ext,
  m.ActionXml.exist('/tpcdi:Action/Customer/ContactInfo/C_PHONE_2') AS HasPhone2,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_2/C_CTRY_CODE)[1]', 'VARCHAR(10)'), '') AS P2_Ctry,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_2/C_AREA_CODE)[1]', 'VARCHAR(10)'), '') AS P2_Area,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_2/C_LOCAL)[1]', 'VARCHAR(20)'), '') AS P2_Local,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_2/C_EXT)[1]', 'VARCHAR(10)'), '') AS P2_Ext,
  m.ActionXml.exist('/tpcdi:Action/Customer/ContactInfo/C_PHONE_3') AS HasPhone3,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_3/C_CTRY_CODE)[1]', 'VARCHAR(10)'), '') AS P3_Ctry,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_3/C_AREA_CODE)[1]', 'VARCHAR(10)'), '') AS P3_Area,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_3/C_LOCAL)[1]', 'VARCHAR(20)'), '') AS P3_Local,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/ContactInfo/C_PHONE_3/C_EXT)[1]', 'VARCHAR(10)'), '') AS P3_Ext,
  -- TaxInfo
  m.ActionXml.exist('/tpcdi:Action/Customer/TaxInfo/C_NAT_TX_ID') AS HasNatTaxID,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/TaxInfo/C_NAT_TX_ID)[1]', 'VARCHAR(4)'), '') AS NatTaxID,
  m.ActionXml.exist('/tpcdi:Action/Customer/TaxInfo/C_LCL_TX_ID') AS HasLclTaxID,
  NULLIF(m.ActionXml.value('(/tpcdi:Action/Customer/TaxInfo/C_LCL_TX_ID)[1]', 'VARCHAR(4)'), '') AS LclTaxID
INTO #CustomerActions
FROM
  dbo.stg_CustomerMgmt AS m
WHERE m.ActionType IN ('NEW', 'UPDCUST', 'INACT');

-- Helpful index for ordering & windowing per customer
CREATE CLUSTERED INDEX IX_CustomerActions
    ON #CustomerActions (CustomerID, ActionTS, ActionOrdinal);

-- Record DImessages - I avoid calling the dbo.sp_LogMessage on purpose because calling it row per row is more complex

-- Invalid customer tier (1, 2, or 3)
INSERT INTO dbo.DImessages (
  MessageDateAndTime,
  BatchID,
  MessageSource,
  MessageText,
  MessageType,
  MessageData
)
SELECT
  SYSDATETIME(),
  @BatchID,
  'DimCustomer',
  'Invalid customer tier',
  'Alert',
  'C_ID = ' + CAST(CustomerID AS VARCHAR(20)) + ', C_TIER = ' + COALESCE(TierRaw, 'NULL')
FROM #CustomerActions
WHERE ActionType IN ('NEW', 'UPDCUST')
  AND TierRaw IS NOT NULL
  AND (TRY_CAST(TierRaw AS INT) IS NULL OR TRY_CAST(TierRaw AS INT) NOT IN (1, 2, 3));

-- DOB out of range (< BatchDate - 100 years OR > BatchDate)
INSERT INTO dbo.DImessages (
  MessageDateAndTime,
  BatchID,
  MessageSource,
  MessageText,
  MessageType,
  MessageData
)
SELECT
  SYSDATETIME(),
  @BatchID,
  'DimCustomer',
  'DOB out of range',
  'Alert',
  'C_ID = ' + CAST(CustomerID AS VARCHAR(20)) + ', C_DOB = ' + DOBRaw
FROM #CustomerActions
WHERE ActionType IN ('NEW', 'UPDCUST')
  AND DOBRaw IS NOT NULL
  AND (
    TRY_CAST(DOBRaw AS DATE) < DATEADD(YEAR, -100, @BatchDate)
    OR TRY_CAST(DOBRaw AS DATE) > @BatchDate
  );

-- Finally we replay actions by (ActionTS, ActionOrdinal) and insert the corresponding values with window functions
-- Specification says that granularity is daily so we need to group by ActionDate and pick the correct values from group

WITH col_upd_propagation_trackers AS (
  SELECT
    *, -- All attributes
    -- Events are always NEW -> UPDCUST -> INACT in chronological order, so we propagate 'ACTIVE' or 'INACTIVE'.
    CASE
        WHEN ActionType = 'NEW'   THEN 'ACTIVE'
        WHEN ActionType = 'INACT' THEN 'INACTIVE'
        ELSE NULL -- UPDCUST keeps previous status
    END AS StatusRaw,
    -- Running trackers: increment when the XML element/attr is present. 
    --  Then all events with same tracker value inherit the attr value from first row that has it.
    SUM(CASE WHEN ActionType IN ('NEW', 'INACT') THEN 1 ELSE 0 END)
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Status,
    SUM(CASE WHEN TaxID IS NOT NULL THEN 1 ELSE 0 END)
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_TaxID,
    SUM(CASE WHEN GenderRaw IS NOT NULL THEN 1 ELSE 0 END)
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Gender,
    SUM(CASE WHEN TierRaw IS NOT NULL THEN 1 ELSE 0 END)
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Tier,
    SUM(CASE WHEN DOBRaw IS NOT NULL THEN 1 ELSE 0 END)
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_DOB,
    SUM(CAST(HasLastName AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_LastName,
    SUM(CAST(HasFirstName AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_FirstName,
    SUM(CAST(HasMiddleInitial AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_MiddleInitial,
    SUM(CAST(HasAddressLine1 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_AddressLine1,
    SUM(CAST(HasAddressLine2 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_AddressLine2,
    SUM(CAST(HasZipCode AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_ZipCode,
    SUM(CAST(HasCity AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_City,
    SUM(CAST(HasStateProv AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_StateProv,
    SUM(CAST(HasCountry AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Country,
    SUM(CAST(HasEmail1 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Email1,
    SUM(CAST(HasEmail2 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Email2,
    SUM(CAST(HasPhone1 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Phone1,
    SUM(CAST(HasPhone2 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Phone2,
    SUM(CAST(HasPhone3 AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Phone3,
    SUM(CAST(HasNatTaxID AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_NatTaxID,
    SUM(CAST(HasLclTaxID AS INT))
      OVER (PARTITION BY CustomerID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_LclTaxID
  FROM #CustomerActions
), propagate_fwd_through_empty_upd_and_attach_inv_day_rn AS (
  SELECT
    ActionOrdinal,
    ActionType,
    ActionTS,
    ActionDate,
    CustomerID,
    -- MAX inside each (CustomerID, tracker_*) carries the last provided value forward (since doesn't select NULLs)
    -- an explicit empty tag (<Tag/> -> NULL) overwrite previous values
    MAX(StatusRaw) OVER (PARTITION BY CustomerID, tracker_Status) AS Status,
    MAX(TaxID) OVER (PARTITION BY CustomerID, tracker_TaxID) AS TaxID,
    MAX(GenderRaw) OVER (PARTITION BY CustomerID, tracker_Gender) AS GenderRaw,
    MAX(TierRaw) OVER (PARTITION BY CustomerID, tracker_Tier) AS TierRaw,
    MAX(DOBRaw) OVER (PARTITION BY CustomerID, tracker_DOB) AS DOBRaw,
    MAX(LastName) OVER (PARTITION BY CustomerID, tracker_LastName) AS LastName,
    MAX(FirstName) OVER (PARTITION BY CustomerID, tracker_FirstName) AS FirstName,
    MAX(MiddleInitial) OVER (PARTITION BY CustomerID, tracker_MiddleInitial) AS MiddleInitial,
    MAX(AddressLine1) OVER (PARTITION BY CustomerID, tracker_AddressLine1) AS AddressLine1,
    MAX(AddressLine2) OVER (PARTITION BY CustomerID, tracker_AddressLine2) AS AddressLine2,
    MAX(ZipCode) OVER (PARTITION BY CustomerID, tracker_ZipCode) AS ZipCode,
    MAX(City) OVER (PARTITION BY CustomerID, tracker_City) AS City,
    MAX(StateProv) OVER (PARTITION BY CustomerID, tracker_StateProv) AS StateProv,
    MAX(Country) OVER (PARTITION BY CustomerID, tracker_Country) AS Country,
    MAX(Email1) OVER (PARTITION BY CustomerID, tracker_Email1) AS Email1,
    MAX(Email2) OVER (PARTITION BY CustomerID, tracker_Email2) AS Email2,
    MAX(P1_Ctry) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P1_Ctry,
    MAX(P1_Area) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P1_Area,
    MAX(P1_Local) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P1_Local,
    MAX(P1_Ext) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P1_Ext,
    MAX(P2_Ctry) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P2_Ctry,
    MAX(P2_Area) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P2_Area,
    MAX(P2_Local) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P2_Local,
    MAX(P2_Ext) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P2_Ext,
    MAX(P3_Ctry) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P3_Ctry,
    MAX(P3_Area) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P3_Area,
    MAX(P3_Local) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P3_Local,
    MAX(P3_Ext) OVER (PARTITION BY CustomerID, tracker_Phone1) AS P3_Ext,
    MAX(NatTaxID) OVER (PARTITION BY CustomerID, tracker_NatTaxID) AS NatTaxID,
    MAX(LclTaxID) OVER (PARTITION BY CustomerID, tracker_LclTaxID) AS LclTaxID,
    -- Keep the last action per (CustomerID, ActionDate) for daily granularity
    ROW_NUMBER() OVER (
      PARTITION BY CustomerID, ActionDate
      ORDER BY ActionTS DESC, ActionOrdinal DESC
    ) AS rn_day
  FROM col_upd_propagation_trackers
), choose_last_event_in_day AS (
  SELECT *
  FROM propagate_fwd_through_empty_upd_and_attach_inv_day_rn
  WHERE rn_day = 1
), customer_from_to_periods AS (
  select 
    *, -- All attributes
    ActionDate AS EffectiveDate,
    LEAD(ActionDate) OVER ( -- This will be null on the last row, so next we coalesce to '9999-12-31'
        PARTITION BY CustomerID
        ORDER BY ActionDate
    ) AS NextEffectiveDate
  from choose_last_event_in_day
)
INSERT INTO dbo.DimCustomer(
  CustomerID,
  TaxID,
  Status,
  LastName,
  FirstName,
  MiddleInitial,
  Gender,
  Tier,
  DOB,
  AddressLine1,
  AddressLine2,
  PostalCode,
  City,
  StateProv,
  Country,
  Phone1,
  Phone2,
  Phone3,
  Email1,
  Email2,
  NationalTaxRateDesc,
  NationalTaxRate,
  LocalTaxRateDesc,
  LocalTaxRate,
  AgencyID,
  CreditRating,
  NetWorth,
  MarketingNameplate,
  IsCurrent,
  BatchID,
  EffectiveDate,
  EndDate
)
SELECT 
  ct.CustomerID,
  ct.TaxID,
  ct.Status,
  ct.LastName,
  ct.FirstName,
  ct.MiddleInitial,
  CASE
    WHEN UPPER(ct.GenderRaw) IN ('M', 'F') THEN UPPER(ct.GenderRaw)
    ELSE 'U' -- Anything that is not M or F is set to U
  END AS Gender,
  TRY_CAST(ct.TierRaw AS NUMERIC(1,0)) TierRaw AS Tier,
  TRY_CAST(ct.DOBRaw AS DATE) AS DOB,
  ct.AddressLine1,
  ct.AddressLine2,
  ct.ZipCode AS PostalCode,
  ct.City,
  ct.StateProv,
  ct.Country,
  -- Construct phone numbers following specifications instructions
  CASE
    WHEN ct.P1_Ctry IS NOT NULL AND ct.P1_Area IS NOT NULL AND ct.P1_Local IS NOT NULL
      THEN '+' + ct.P1_Ctry + ' (' + ct.P1_Area + ') ' + ct.P1_Local + COALESCE(ct.P1_Ext, '')
    WHEN ct.P1_Ctry IS NULL AND ct.P1_Area IS NOT NULL AND ct.P1_Local IS NOT NULL
      THEN '(' + ct.P1_Area + ') ' + ct.P1_Local + COALESCE(ct.P1_Ext, '')
    WHEN ct.P1_Area IS NULL AND ct.P1_Local IS NOT NULL
      THEN ct.P1_Local + COALESCE(ct.P1_Ext, '')
    ELSE NULL
  END AS Phone1,
  CASE
    WHEN ct.P2_Ctry IS NOT NULL AND ct.P2_Area IS NOT NULL AND ct.P2_Local IS NOT NULL
      THEN '+' + ct.P2_Ctry + ' (' + ct.P2_Area + ') ' + ct.P2_Local + COALESCE(ct.P2_Ext, '')
    WHEN ct.P2_Ctry IS NULL AND ct.P2_Area IS NOT NULL AND ct.P2_Local IS NOT NULL
      THEN '(' + ct.P2_Area + ') ' + ct.P2_Local + COALESCE(ct.P2_Ext, '')
    WHEN ct.P2_Area IS NULL AND ct.P2_Local IS NOT NULL
      THEN ct.P2_Local + COALESCE(ct.P2_Ext, '')
    ELSE NULL
  END AS Phone2,
  CASE
    WHEN ct.P3_Ctry IS NOT NULL AND ct.P3_Area IS NOT NULL AND ct.P3_Local IS NOT NULL
      THEN '+' + ct.P3_Ctry + ' (' + ct.P3_Area + ') ' + ct.P3_Local + COALESCE(ct.P3_Ext, '')
    WHEN ct.P3_Ctry IS NULL AND ct.P3_Area IS NOT NULL AND ct.P3_Local IS NOT NULL
      THEN '(' + ct.P3_Area + ') ' + ct.P3_Local + COALESCE(ct.P3_Ext, '')
    WHEN ct.P3_Area IS NULL AND ct.P3_Local IS NOT NULL
      THEN ct.P3_Local + COALESCE(ct.P3_Ext, '')
    ELSE NULL
  END AS Phone3,
  ct.Email1,
  ct.Email2,
  nat.TX_NAME AS NationalTaxRateDesc,
  nat.TX_RATE AS NationalTaxRate,
  lcl.TX_NAME AS LocalTaxRateDesc,
  lcl.TX_RATE AS LocalTaxRate,
  -- From prospect: Information only valid for last row (most recent)
  CASE WHEN ct.NextEffectiveDate IS NULL THEN p.AgencyID END AS AgencyID,
  CASE WHEN ct.NextEffectiveDate IS NULL THEN p.CreditRating END AS CreditRating,
  CASE WHEN ct.NextEffectiveDate IS NULL THEN p.NetWorth END AS NetWorth,
  CASE WHEN ct.NextEffectiveDate IS NULL THEN p.MarketingNameplate END AS MarketingNameplate,
  CASE WHEN ct.NextEffectiveDate IS NULL THEN 1 ELSE 0 END AS IsCurrent,
  @BatchID AS BatchID,
  ct.EffectiveDate,
  COALESCE(ct.NextEffectiveDate, CAST('9999-12-31' AS DATE)) AS EndDate -- So that current rows (NULL) get '9999-12-31'
FROM customer_from_to_periods ct
LEFT JOIN dbo.TaxRate AS nat
    ON nat.TX_ID = ct.NatTaxID
LEFT JOIN dbo.TaxRate AS lcl
    ON lcl.TX_ID = ct.LclTaxID
LEFT JOIN dbo.Prospect AS p
    ON  ct.NextEffectiveDate IS NULL
    AND UPPER(p.LastName) = UPPER(ct.LastName)
    AND UPPER(p.FirstName) = UPPER(ct.FirstName)
    AND UPPER(p.AddressLine1) = UPPER(ct.AddressLine1)
    AND UPPER(COALESCE(p.AddressLine2, '')) = UPPER(COALESCE(ct.AddressLine2, ''))
    AND UPPER(p.PostalCode) = UPPER(ct.PostalCode);

SET @RowCount = @@ROWCOUNT;

DROP TABLE IF EXISTS #CustomerActions; -- clean up

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
