-- ETL STUB

/* Instructions for historical transformation from the specification document:

4.5.2 DimBroker

Data for DimBroker comes from the HR extract file HR.csv. Those employees from the HR file
that are brokers (as indicated by the EmployeeJobCode) will have data copied to the Broker
table.

The Broker table is structured as a history tracking dimension table. However, nothing in the
input file will provide any history of changes over time; it is simply a snapshot of the current
state of the HR data.

> Rationale: Although changes to DimBroker might be expected in a “real world” brokerage warehouse, the rate
> of change in this table is so low as to be inconsequential to benchmark results.

When inserting records from HR.csv into DimBroker:
  - Records where EmployeeJobCode is not 314 are not broker records, and are ignored. 
    The remaining steps are for records where the job code is 314.
  - BrokerID, ManagerID, FirstName, LastName, MiddleInitial, Branch, Office and Phone are
    obtained from these fields of the HR.csv file: EmployeeID, ManagerID,
    EmployeeFirstName, EmployeeLastName, EmployeeMI, EmployeeBranch, EmployeeOffice
    and EmployeePhone.
  - SK_BrokerID is set appropriately for new records as described in section 4.4.1.3.
  - IsCurrent is set to true
  - EffectiveDate is set to the earliest date in the DimDate table and EndDate is set to 9999-12-31.
  - BatchID is set as described in section 4.4.2.
*/

/* Source columns:

EmployeeID varchar(20), ManagerID varchar(20), EmployeeLastName varchar(50),
EmployeeFirstName varchar(50), EmployeeMI varchar(1), EmployeeJobCode varchar(20),
EmployeeBranch varchar(50), EmployeeOffice varchar(50), EmployeePhone varchar(14)
*/

/* Target columns:

BrokerID NUMERIC(11,0), ManagerID NUMERIC(11,0), FirstName CHAR(50)
LastName CHAR(50), MiddleInitial CHAR(1), Branch CHAR(50), Office CHAR(50)
Phone CHAR(14), IsCurrent BIT, BatchID NUMERIC(5,0), EffectiveDate DATE
EndDate DATE*/

-- BatchID is handled from the orchestrator through "SESSION_CONTEXT".
DECLARE @BatchID   NUMERIC(5,0) = CAST(SESSION_CONTEXT(N'BatchID') AS NUMERIC(5,0));
DECLARE @BatchDate DATE         = (SELECT MIN(DateValue) FROM dbo.DimDate);
DECLARE @RowCount  INT;

-- Single ETL query
INSERT INTO dbo.DimBroker ( 
  BrokerID,
  ManagerID,
  FirstName,
  LastName,
  MiddleInitial,
  Branch,
  Office,
  Phone,
  IsCurrent,
  BatchID,
  EffectiveDate,
  EndDate
)
SELECT 
  CAST(EmployeeID AS NUMERIC(11,0)),
  CAST(ManagerID AS NUMERIC(11,0)),
  EmployeeFirstName,
  EmployeeLastName,
  EmployeeMI,
  EmployeeBranch,
  EmployeeOffice,
  EmployeePhone,
  1 as IsCurrent,
  CAST(@BatchID AS NUMERIC(5,0)) as BatchID,
  @BatchDate as EffectiveDate,
  '9999-12-31' as EndDate
FROM dbo.stg_HR
WHERE 
  EmployeeJobCode = '314';

SET @RowCount = @@ROWCOUNT;

EXEC dbo.sp_ReportRowCount @RowCount = @RowCount;