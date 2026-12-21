/* Source:

CREATE TABLE dbo.stg_CustomerMgmt (
  ActionOrdinal int NOT NULL, ActionType varchar(16) NOT NULL,
  ActionTS datetime2(3) NOT NULL, ActionXml xml NOT NULL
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

When populating fields of the DimAccount table, for each account identified in the record:
1. When ./@ActionType is ‘NEW’ or ‘ADDACCT’
  - AccountID, AccountDesc and TaxStatus fields are copied from
    Customer/Account/@CA_ID, Customer/Account/CA_NAME and
    Customer/Account/@CA_TAX_ST respectively.
  - SK_BrokerID and SK_CustomerID are set by obtaining the associated surrogate keys by
    matching Customer/Account/CA_B_ID with DimBroker.BrokerID and Customer/@C_ID
    (from the parent Customer element) with DimCustomer.CustomerID where the date
    portion of ./@ActionTS >= EffectiveDate and the date portion of ./@ActionTS <= EndDate.
    The BrokerID and CustomerID matches are guaranteed to succeed.
  - Status is set to ‘ACTIVE’.
2. When ./@ActionType is ‘UPDACCT’
  - Fields that exist in the Source Data should be transformed to the target fields as
    described above.
  - Fields that do not exist in the Source Data retain their values from the current record in
    DimAccount.
3. When ./@ActionType is ‘CLOSEACCT’
  - Status is set to ‘INACTIVE’
4. When ./@ActionType is ‘UPDCUST’
  - For each account held by the customer being updated, perform an update to:
    Set SK_CustomerID to the associated customer’s DimCustomer current record after it has
    been updated.
5. When ./@ActionType is ‘INACT’
  - For each account held by the customer being marked as inactive, perform an update to:
  - Set SK_CustomerID to the associated customer’s DimCustomer record after it has been
    marked ‘INACTIVE’.
  - Set Status to ‘INACTIVE’.

- IsCurrent, EffectiveDate, and EndDate are set as described in section 4.4.1, with
  EffectiveDate being assigned the date value from the date portion of ./@ActionTS.
- BatchID is set as described in section 4.4.2.
*/

DECLARE @BatchID NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE = CAST(SESSION_CONTEXT(N'BatchDate') AS DATE);
DECLARE @RowCount INT;

-- Create #temporary table to hold the account actions events
DROP TABLE IF EXISTS #AccountActions; -- in case previous execution left it polluted

-- The difference here with DimCustomer is that a single event xml can contain multiple accounts, 
-- so we need to use OUTER APPLY to unnest it into multiple rows. I actually had to look this XML stuff up with AI.
WITH XMLNAMESPACES ('http://www.tpc.org/tpc-di' AS tpcdi)
SELECT
  m.ActionOrdinal,
  m.ActionType,
  m.ActionTS,
  CAST(m.ActionTS AS DATE) AS ActionDate,
  -- Attributes on parent /Action/Customer
  m.ActionXml.value('(/tpcdi:Action/Customer/@C_ID)[1]', 'NUMERIC(11,0)') AS CustomerID,
  -- Attributes on /Action/Customer/Account (NULL for action types: UPDCUST and INACT)
  a.acct.value('@CA_ID', 'NUMERIC(11,0)') AS AccountID,
  a.acct.exist('CA_NAME') AS HasAccountDesc,
  NULLIF(a.acct.value('(CA_NAME)[1]', 'VARCHAR(50)'), '') AS AccountDesc,
  a.acct.exist('@CA_TAX_ST') AS HasTaxStatus,
  NULLIF(a.acct.value('@CA_TAX_ST', 'VARCHAR(50)'), '') AS TaxStatus,
  a.acct.exist('CA_B_ID') AS HasBrokerID,
  NULLIF(a.acct.value('(CA_B_ID)[1]', 'VARCHAR(50)'), '') AS BrokerID
INTO #AccountActions
FROM dbo.stg_CustomerMgmt AS m
  OUTER APPLY m.ActionXml.nodes('/tpcdi:Action/Customer/Account') AS a(acct)
WHERE m.ActionType IN ('NEW', 'ADDACCT', 'UPDACCT', 'CLOSEACCT', 'UPDCUST', 'INACT');

-- Replay account actions in #AccountActions similarly to how it was done in DimCustomer.
-- The difference here is that UPDCUST and INACT are customer events, 
-- we need to replicate to all of their accounts first.

WITH account_lifetime_for_customer_action_effect AS (
  SELECT
    AccountID,
    CustomerID,
    MIN(CASE WHEN ActionType IN ('NEW', 'ADDACCT') THEN ActionTS END) AS OpenTS,
    MIN(CASE WHEN ActionType = 'CLOSEACCT' THEN ActionTS END) AS CloseTS
  FROM #AccountActions
  WHERE AccountID IS NOT NULL
  GROUP BY AccountID, CustomerID
), actions_enriched_with_customer_accounts AS (
  -- For account actions which already had AccountID and CustomerID, just copy over.
  SELECT -- Columns explicitly stated to ensure UNON ALL matches them correctly.
    ActionOrdinal,
    ActionType,
    ActionTS,
    ActionDate,
    CustomerID,
    AccountID,
    HasAccountDesc,
    AccountDesc,
    HasTaxStatus,
    TaxStatus,
    HasBrokerID,
    BrokerID
  FROM #AccountActions
  WHERE ActionType IN ('NEW', 'ADDACCT', 'UPDACCT', 'CLOSEACCT')
  UNION ALL -- Add all the customer actions (UPDCUST, INACT) replicated for all associated accounts.
  SELECT
    m.ActionOrdinal,
    m.ActionType,
    m.ActionTS,
    m.ActionDate,
    m.CustomerID,
    a.AccountID,
    -- No account details are changed in these actions, so propagate latest values.
    CAST(0 AS BIT) AS HasAccountDesc,
    NULL AS AccountDesc,
    CAST(0 AS BIT) AS HasTaxStatus,
    NULL AS TaxStatus,
    CAST(0 AS BIT) AS HasBrokerID,
    NULL AS BrokerID
  FROM #AccountActions AS m
  INNER JOIN account_lifetime_for_customer_action_effect AS a
    ON a.CustomerID = m.CustomerID
    AND m.ActionTS  >= a.OpenTS
    AND (a.CloseTS IS NULL OR m.ActionTS < a.CloseTS)
  WHERE m.ActionType IN ('UPDCUST', 'INACT')
), col_upd_propagation_trackers AS (
  SELECT
    *, --All attributes,
    -- Lifecycle events to propagate 'ACTIVE' or 'INACTIVE'
    CASE
      WHEN ActionType IN ('NEW','ADDACCT')   THEN 'ACTIVE'
      WHEN ActionType IN ('CLOSEACCT','INACT') THEN 'INACTIVE'
      ELSE NULL -- UPDACCT and UPDCUST keep previous status
    END AS StatusRaw,
    -- Running trackers: increment when the XML element/attr is present. 
    --  Then all events with same tracker value inherit the attr value from first row that has it.
    SUM(CASE WHEN ActionType IN ('NEW','ADDACCT','CLOSEACCT','INACT') THEN 1 ELSE 0 END)
      OVER (PARTITION BY AccountID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_Status,
    SUM(CAST(HasAccountDesc AS INT))
      OVER (PARTITION BY AccountID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_AccountDesc,
    SUM(CAST(HasTaxStatus AS INT))
      OVER (PARTITION BY AccountID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_TaxStatus,
    SUM(CAST(HasBrokerID AS INT))
      OVER (PARTITION BY AccountID ORDER BY ActionTS, ActionOrdinal
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS tracker_BrokerID
  FROM actions_enriched_with_customer_accounts
), propagate_fwd_through_empty_upd_and_attach_inv_day_rn AS (
  SELECT
    ActionOrdinal,
    ActionType,
    ActionTS,
    ActionDate,
    CustomerID,
    AccountID,
    -- MAX inside each (AccountID, tracker_*) carries the last provided value forward (since doesn't select NULLs)
    -- an explicit empty tag (<Tag/> -> NULL) overwrite previous values
    MAX(StatusRaw) OVER (PARTITION BY AccountID, tracker_Status) AS Status,
    MAX(AccountDesc) OVER (PARTITION BY AccountID, tracker_AccountDesc) AS AccountDesc,
    MAX(TaxStatus) OVER (PARTITION BY AccountID, tracker_TaxStatus) AS TaxStatus,
    MAX(BrokerID) OVER (PARTITION BY AccountID, tracker_BrokerID) AS BrokerID,
    -- Keep the last action per (AccountID, ActionDate) for daily granularity
    ROW_NUMBER() OVER (
      PARTITION BY AccountID, ActionDate
      ORDER BY ActionTS DESC, ActionOrdinal DESC
    ) AS rn_day
  FROM col_upd_propagation_trackers
), choose_last_event_in_day AS (
  SELECT *
  FROM propagate_fwd_through_empty_upd_and_attach_inv_day_rn
  WHERE rn_day = 1
), account_from_to_periods AS (
  SELECT 
    *, -- All attributes
    ActionDate AS EffectiveDate,
    LEAD(ActionDate) OVER ( -- This will be null on the last row, so next we coalesce to '9999-12-31'
        PARTITION BY AccountID
        ORDER BY ActionDate
    ) AS NextEffectiveDate
  FROM choose_last_event_in_day
)
INSERT INTO dbo.DimAccount ( 
  AccountID,
  SK_BrokerID,
  SK_CustomerID,
  Status,
  AccountDesc,
  TaxStatus,
  IsCurrent,
  BatchID,
  EffectiveDate,
  EndDate
)
SELECT 
  t.AccountID,
  b.SK_BrokerID,
  c.SK_CustomerID,
  t.Status,
  t.AccountDesc,
  t.TaxStatus,
  CASE WHEN t.NextEffectiveDate IS NULL THEN 1 ELSE 0 END AS IsCurrent,
  @BatchID AS BatchID,
  t.EffectiveDate,
  COALESCE(t.NextEffectiveDate, CAST('9999-12-31' AS DATE)) AS EndDate -- So that current rows (NULL) get '9999-12-31'
FROM account_from_to_periods AS t
  INNER JOIN dbo.DimCustomer AS c
    ON c.CustomerID = t.CustomerID
    AND t.EffectiveDate >= c.EffectiveDate
    AND t.EffectiveDate <  c.EndDate
  LEFT JOIN dbo.DimBroker as b
    ON b.BrokerID = t.BrokerID
    AND t.EffectiveDate >= b.EffectiveDate
    AND t.EffectiveDate <  b.EndDate;

SET @RowCount = @@ROWCOUNT;

DROP TABLE IF EXISTS #AccountActions; -- clean up

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;