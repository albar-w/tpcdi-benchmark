/* Source:
CREATE TABLE dbo.stg_Account (
  CDC_FLAG varchar(1), CDC_DSN varchar(20), CA_ID varchar(20), CA_B_ID varchar(20),
  CA_C_ID varchar(20), CA_NAME varchar(50), CA_TAX_ST varchar(20), CA_ST_ID varchar(4)
);
*/

/* Target:

CREATE TABLE dbo.DimAccount (
  SK_AccountID   NUMERIC(11,0) IDENTITY(1,1) NOT NULL PRIMARY KEY,
  AccountID      NUMERIC(11,0) NOT NULL,
  SK_BrokerID    NUMERIC(11,0) NOT NULL,
  SK_CustomerID  NUMERIC(11,0) NOT NULL,
  Status         CHAR(10)      NOT NULL,
  AccountDesc    CHAR(50)      NULL,
  TaxStatus      NUMERIC(1,0)  NULL CHECK (TaxStatus IN (0, 1, 2)),
  IsCurrent      BIT           NOT NULL,
  BatchID        NUMERIC(5,0)  NOT NULL,
  EffectiveDate  DATE          NOT NULL,
  EndDate        DATE          NOT NULL
);
*/

/* Instructions:
DimAccount data is obtained from the data file Account.txt. CA_ID is the natural key for the
Account data. The StatusType table will be referenced in the transformation.

When CDC_FLAG is “I”, a new DimAccount record is inserted. When CDC_FLAG is “U”, the
updates to DimAccount are implemented in a history-tracking manner as described in 4.4.1.

Updates to associated customer records require history-tracking updates to all of the
customer’s accounts where IsCurrent=1. The value of SK_CustomerID must be set to the
value of DimCustomer.SK_CustomerID in the newest customer record. If the customer’s
status has changed to inactive, then the Status of all associated accounts must be set to
‘INACTIVE’.

Note: More than one update to the same Account may occur during this phase (i.e. on the same
day) and should be handled as described in 4.4.1.5.

When populating fields of the DimAccount table:
  - AccountID, AccountDesc and TaxStatus fields are copied from CA_ID, CA_NAME and
    CA_TAX_ST respectively.
  - SK_BrokerID and SK_CustomerID are set by obtaining surrogate keys by matching
    CA_B_ID with DimBroker.BrokerID where IsCurrent = 1 and CA_C_ID with
    DimCustomer.CustomerID where IsCurrent = 1. The BrokerID and CustomerID matches
    are guaranteed to succeed due to the referential integrity of the OLTP database. This
    dependency of DimAccount on DimCustomer requires that any update to a customer’s
    DimCustomer records must be completed before updates to that customer’s DimAccount
    records.
  - Status is copied from ST_NAME of the StatusType table by matching CA_ST_ID with ST_ID
    of the StatusType table.
  - IsCurrent, EffectiveDate, and EndDate are set as described in section 4.4.1.
  - BatchID is set as described in section 4.4.2.
*/

DECLARE @BatchID NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE = CAST(SESSION_CONTEXT(N'BatchDate') AS DATE);
DECLARE @RowCount INT;

DROP TABLE IF EXISTS #StagedAccouts; -- in case previous execution left it polluted

-- Compute new rows being inserted into temp table
WITH inv_sorted_daily_snapshots AS (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY CA_ID
      ORDER BY CDC_DSN DESC -- The sequence number
    ) AS rn
  FROM dbo.stg_Account
), last_daily_snapshot AS (
  SELECT *
  FROM inv_sorted_daily_snapshots
  WHERE rn = 1
)
SELECT
  CA_ID AS AccountID, 
  CA_NAME AS AccountDesc,
  CA_TAX_ST AS TaxStatus,
  b.SK_BrokerID AS SK_BrokerID,
  c.SK_CustomerID AS SK_CustomerID,
  CASE
    WHEN c.Status = 'INACTIVE' THEN 'INACTIVE' -- Customer ended up inactive, this account should too
    ELSE st.ST_NAME
  END AS Status,
  1 AS IsCurrent,
  @BatchID AS BatchID,
  @BatchDate AS EffectiveDate,
  CAST('9999-12-31' AS DATE) AS EndDate -- Latest snapshot entry is current
INTO #StagedAccounts
FROM last_daily_snapshot ca
INNER JOIN dbo.StatusType st 
  ON ca.CA_ST_ID = st.ST_ID
INNER JOIN dbo.DimBroker b 
  ON ca.CA_B_ID = b.BrokerID AND b.IsCurrent = 1
INNER JOIN dbo.DimCustomer c
  ON ca.CA_C_ID = c.CustomerID AND c.IsCurrent = 1;

-- Helpful index for the append step (not exists check) and expiring update.
CREATE UNIQUE CLUSTERED INDEX IX_StagedAccounts_AccountID
  ON #StagedAccounts (AccountID);

-- Need to expire all accounts where IsCurrent = 1, pointing to customers where IsCurrent = 0 - they changed.
INSERT INTO #StagedAccounts (
  AccountID, SK_BrokerID, SK_CustomerID, Status, AccountDesc, TaxStatus,
  IsCurrent, BatchID, EffectiveDate, EndDate
)
SELECT
  a.AccountID,
  a.SK_BrokerID,
  c_new.SK_CustomerID AS SK_CustomerID,
  CASE
    WHEN c_new.Status = 'INACTIVE' THEN 'INACTIVE'  -- Customer ended up inactive, this account should too
    ELSE a.Status
  END AS Status,
  a.AccountDesc,
  a.TaxStatus,
  1 AS IsCurrent,
  @BatchID AS BatchID,
  @BatchDate AS EffectiveDate,
  CAST('9999-12-31' AS DATE) AS EndDate
FROM dbo.DimAccount AS a
INNER JOIN dbo.DimCustomer AS c_old
  ON c_old.SK_CustomerID = a.SK_CustomerID
  AND c_old.IsCurrent = 0
INNER JOIN dbo.DimCustomer AS c_new
  ON  c_new.CustomerID = c_old.CustomerID
  AND c_new.IsCurrent = 1
WHERE a.IsCurrent = 1
  AND c_new.SK_CustomerID <> a.SK_CustomerID -- Customer got a newer version than the one currently pointed
  AND NOT EXISTS ( -- Otherwise the update in Accounts.txt itself would be enough, this avoids duplicating rows
    SELECT 1
    FROM #StagedAccounts AS s
    WHERE s.AccountID = a.AccountID
  );

-- Expire changed account entries, then insert new rows with changes.

UPDATE a
SET a.IsCurrent = 0, a.EndDate = @BatchDate
FROM dbo.DimAccount AS a
INNER JOIN #StagedAccounts AS s
  ON s.AccountID = a.AccountID
WHERE a.IsCurrent = 1;

INSERT INTO dbo.DimAccount (
  AccountID, SK_BrokerID, SK_CustomerID, Status, AccountDesc, TaxStatus,
  IsCurrent, BatchID, EffectiveDate, EndDate
)
SELECT
  AccountID, SK_BrokerID, SK_CustomerID, Status, AccountDesc, TaxStatus,
  IsCurrent, BatchID, EffectiveDate, EndDate
FROM #StagedAccounts;

SET @RowCount = @@ROWCOUNT;

DROP TABLE IF EXISTS #StagedAccounts; -- clean up

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;
