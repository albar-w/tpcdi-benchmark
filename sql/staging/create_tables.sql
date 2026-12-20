-- Raw DIGen fields stay as text; conversions and data-quality rules belong in ETL.
CREATE TABLE dbo.stg_BatchDate (BatchDate varchar(10) NOT NULL);
CREATE TABLE dbo.stg_Date (
    DateID varchar(20), DateValue varchar(10), DateDesc varchar(30),
    CalendarYearID varchar(20), CalendarYearDesc varchar(30), CalendarQtrID varchar(20),
    CalendarQtrDesc varchar(30), CalendarMonthID varchar(20), CalendarMonthDesc varchar(30),
    CalendarWeekID varchar(20), CalendarWeekDesc varchar(30), DayOfWeekNum varchar(20),
    DayOfWeekDesc varchar(20), FiscalYearID varchar(20), FiscalYearDesc varchar(30),
    FiscalQtrID varchar(20), FiscalQtrDesc varchar(30), HolidayFlag varchar(5)
);
CREATE TABLE dbo.stg_Time (
    TimeID varchar(20), TimeValue varchar(16), HourID varchar(20), HourDesc varchar(20),
    MinuteID varchar(20), MinuteDesc varchar(20), SecondID varchar(20), SecondDesc varchar(20),
    MarketHoursFlag varchar(5), OfficeHoursFlag varchar(5)
);
CREATE TABLE dbo.stg_StatusType (ST_ID varchar(4), ST_NAME varchar(10));
CREATE TABLE dbo.stg_TaxRate (TX_ID varchar(4), TX_NAME varchar(50), TX_RATE varchar(20));
CREATE TABLE dbo.stg_TradeType (
    TT_ID varchar(3), TT_NAME varchar(12), TT_IS_SELL varchar(1), TT_IS_MRKT varchar(1)
);
CREATE TABLE dbo.stg_Industry (IN_ID varchar(2), IN_NAME varchar(50), IN_SC_ID varchar(4));
CREATE TABLE dbo.stg_HR (
    EmployeeID varchar(20), ManagerID varchar(20), EmployeeLastName varchar(50),
    EmployeeFirstName varchar(50), EmployeeMI varchar(1), EmployeeJobCode varchar(20),
    EmployeeBranch varchar(50), EmployeeOffice varchar(50), EmployeePhone varchar(14)
);
CREATE TABLE dbo.stg_CustomerMgmt (
    ActionOrdinal int NOT NULL, ActionType varchar(16) NOT NULL,
    ActionTS datetime2(3) NOT NULL, ActionXml xml NOT NULL
);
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
CREATE TABLE dbo.stg_Account (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), CA_ID varchar(20), CA_B_ID varchar(20),
    CA_C_ID varchar(20), CA_NAME varchar(50), CA_TAX_ST varchar(20), CA_ST_ID varchar(4)
);
CREATE TABLE dbo.stg_Prospect (
    AgencyID varchar(30), LastName varchar(30), FirstName varchar(30), MiddleInitial varchar(1),
    Gender varchar(1), AddressLine1 varchar(80), AddressLine2 varchar(80), PostalCode varchar(12),
    City varchar(25), StateProv varchar(20), Country varchar(24), Phone varchar(30),
    Income varchar(20), NumberCars varchar(20), NumberChildren varchar(20), MaritalStatus varchar(1),
    Age varchar(20), CreditRating varchar(20), OwnOrRentFlag varchar(1), Employer varchar(30),
    NumberCreditCards varchar(20), NetWorth varchar(20)
);
CREATE TABLE dbo.stg_FINWIRE_CMP (
    PTS varchar(15), RecType varchar(3), CompanyName varchar(60), CIK varchar(10),
    Status varchar(4), IndustryID varchar(2), SPrating varchar(4), FoundingDate varchar(8),
    AddrLine1 varchar(80), AddrLine2 varchar(80), PostalCode varchar(12), City varchar(25),
    StateProvince varchar(20), Country varchar(24), CEOname varchar(46), Description varchar(150),
    SourceSequence bigint NOT NULL
);

CREATE TABLE dbo.stg_FINWIRE_SEC (
    PTS varchar(15), RecType varchar(3), Symbol varchar(15), IssueType varchar(6),
    Status varchar(4), Name varchar(70), ExID varchar(6), ShOut varchar(13),
    FirstTradeDate varchar(8), FirstTradeExchg varchar(8), Dividend varchar(12),
    CoNameOrCIK varchar(60),
    SourceSequence bigint NOT NULL
);

CREATE TABLE dbo.stg_FINWIRE_FIN (
    PTS varchar(15), RecType varchar(3), [Year] varchar(4), Quarter varchar(1),
    QtrStartDate varchar(8), PostingDate varchar(8), Revenue varchar(17), Earnings varchar(17),
    EPS varchar(12), DilutedEPS varchar(12), Margin varchar(12), Inventory varchar(17),
    Assets varchar(17), Liabilities varchar(17), ShOut varchar(13), DilutedShOut varchar(13),
    CoNameOrCIK varchar(60),
    SourceSequence bigint NOT NULL
);
CREATE TABLE dbo.stg_DailyMarket (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), DM_DATE varchar(10), DM_S_SYMB varchar(15),
    DM_CLOSE varchar(20), DM_HIGH varchar(20), DM_LOW varchar(20), DM_VOL varchar(20)
);
CREATE TABLE dbo.stg_Trade (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), T_ID varchar(20), T_DTS varchar(30),
    T_ST_ID varchar(4), T_TT_ID varchar(3), T_IS_CASH varchar(5), T_S_SYMB varchar(15),
    T_QTY varchar(20), T_BID_PRICE varchar(20), T_CA_ID varchar(20), T_EXEC_NAME varchar(64),
    T_TRADE_PRICE varchar(20), T_CHRG varchar(20), T_COMM varchar(20), T_TAX varchar(20)
);
CREATE TABLE dbo.stg_TradeHistory (TH_T_ID varchar(20), TH_DTS varchar(30), TH_ST_ID varchar(4));
CREATE TABLE dbo.stg_CashTransaction (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), CT_CA_ID varchar(20), CT_DTS varchar(30),
    CT_AMT varchar(20), CT_NAME varchar(100)
);
CREATE TABLE dbo.stg_HoldingHistory (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), HH_H_T_ID varchar(20), HH_T_ID varchar(20),
    HH_BEFORE_QTY varchar(20), HH_AFTER_QTY varchar(20)
);
CREATE TABLE dbo.stg_WatchHistory (
    CDC_FLAG varchar(1), CDC_DSN varchar(20), W_C_ID varchar(20), W_S_SYMB varchar(15),
    W_DTS varchar(30), W_ACTION varchar(4)
);
CREATE TABLE dbo.stg_Audit (
    SourceFile varchar(255), DataSet varchar(100), BatchID varchar(20), [Date] varchar(10),
    Attribute varchar(100), Value varchar(32), DValue varchar(32)
);

-- Batch 1 files have the same payload as incrementals, but no CDC prefix.
GO
CREATE OR ALTER VIEW dbo.stg_DailyMarket_Historical AS
SELECT DM_DATE, DM_S_SYMB, DM_CLOSE, DM_HIGH, DM_LOW, DM_VOL FROM dbo.stg_DailyMarket;
GO
CREATE OR ALTER VIEW dbo.stg_Trade_Historical AS
SELECT T_ID, T_DTS, T_ST_ID, T_TT_ID, T_IS_CASH, T_S_SYMB, T_QTY, T_BID_PRICE, T_CA_ID,
       T_EXEC_NAME, T_TRADE_PRICE, T_CHRG, T_COMM, T_TAX FROM dbo.stg_Trade;
GO
CREATE OR ALTER VIEW dbo.stg_CashTransaction_Historical AS
SELECT CT_CA_ID, CT_DTS, CT_AMT, CT_NAME FROM dbo.stg_CashTransaction;
GO
CREATE OR ALTER VIEW dbo.stg_HoldingHistory_Historical AS
SELECT HH_H_T_ID, HH_T_ID, HH_BEFORE_QTY, HH_AFTER_QTY FROM dbo.stg_HoldingHistory;
GO
CREATE OR ALTER VIEW dbo.stg_WatchHistory_Historical AS
SELECT W_C_ID, W_S_SYMB, W_DTS, W_ACTION FROM dbo.stg_WatchHistory;
