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

-- Apply dbo.stg_Account changes in numeric CDC_DSN order and preserve SCD2 history.
EXEC dbo.sp_ReportRowCount 0;
