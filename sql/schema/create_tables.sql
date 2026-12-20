-- ============================================================================
-- TPC-DI Data Warehouse Schema (SQL Server T-SQL)
-- Base / Meta-type mappings:
--   BOOLEAN     -> BIT
--   CHAR(n)     -> CHAR(n)
--   DATE        -> DATE
--   DATETIME    -> DATETIME2(3)
--   TIME        -> TIME(3)
--   NUM(m,n)    -> NUMERIC(m,n)
--   SNUM(m,n)   -> NUMERIC(m,n)
--   BALANCE_T   -> NUMERIC(12,2)
--   FIN_AGG_T   -> NUMERIC(15,2)
--   IDENT_T     -> NUMERIC(11,0)
--   S_COUNT_T   -> NUMERIC(12,0)
--   S_PRICE_T   -> NUMERIC(8,2)
--   SK_T        -> NUMERIC(11,0)
--   TRADE_T     -> NUMERIC(15,0)
--   VALUE_T     -> NUMERIC(10,2)
-- ============================================================================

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

CREATE TABLE dbo.DimBroker (
    SK_BrokerID    NUMERIC(11,0) IDENTITY(1,1) NOT NULL PRIMARY KEY,
    BrokerID       NUMERIC(11,0) NOT NULL,
    ManagerID      NUMERIC(11,0) NULL,
    FirstName      CHAR(50)      NOT NULL,
    LastName       CHAR(50)      NOT NULL,
    MiddleInitial  CHAR(1)       NULL,
    Branch         CHAR(50)      NULL,
    Office         CHAR(50)      NULL,
    Phone          CHAR(14)      NULL,
    IsCurrent      BIT           NOT NULL,
    BatchID        NUMERIC(5,0)  NOT NULL,
    EffectiveDate  DATE          NOT NULL,
    EndDate        DATE          NOT NULL
);

CREATE TABLE dbo.DimCompany (
    SK_CompanyID   NUMERIC(11,0) IDENTITY(1,1) NOT NULL PRIMARY KEY,
    CompanyID      NUMERIC(11,0) NOT NULL,
    Status         CHAR(10)      NOT NULL,
    Name           CHAR(60)      NOT NULL,
    Industry       CHAR(50)      NOT NULL,
    SPrating       CHAR(4)       NULL,
    isLowGrade     BIT           NULL,
    CEO            CHAR(100)     NOT NULL,
    AddressLine1   CHAR(80)      NULL,
    AddressLine2   CHAR(80)      NULL,
    PostalCode     CHAR(12)      NOT NULL,
    City           CHAR(25)      NOT NULL,
    StateProv      CHAR(20)      NOT NULL,
    Country        CHAR(24)      NULL,
    Description    CHAR(150)     NOT NULL,
    FoundingDate   DATE          NULL,
    IsCurrent      BIT           NOT NULL,
    BatchID        NUMERIC(5,0)  NOT NULL,
    EffectiveDate  DATE          NOT NULL,
    EndDate        DATE          NOT NULL
);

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

CREATE TABLE dbo.DimDate (
    SK_DateID         NUMERIC(11,0) NOT NULL PRIMARY KEY,
    DateValue         DATE          NOT NULL,
    DateDesc          CHAR(20)      NOT NULL,
    CalendarYearID    NUMERIC(4,0)  NOT NULL,
    CalendarYearDesc  CHAR(20)      NOT NULL,
    CalendarQtrID     NUMERIC(5,0)  NOT NULL,
    CalendarQtrDesc   CHAR(20)      NOT NULL,
    CalendarMonthID   NUMERIC(6,0)  NOT NULL,
    CalendarMonthDesc CHAR(20)      NOT NULL,
    CalendarWeekID    NUMERIC(6,0)  NOT NULL,
    CalendarWeekDesc  CHAR(20)      NOT NULL,
    DayOfWeekNum      NUMERIC(1,0)  NOT NULL,
    DayOfWeekDesc     CHAR(10)      NOT NULL,
    FiscalYearID      NUMERIC(4,0)  NOT NULL,
    FiscalYearDesc    CHAR(20)      NOT NULL,
    FiscalQtrID       NUMERIC(5,0)  NOT NULL,
    FiscalQtrDesc     CHAR(20)      NOT NULL,
    HolidayFlag       BIT           NULL
);

CREATE TABLE dbo.DimSecurity (
    SK_SecurityID        NUMERIC(11,0) IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Symbol               CHAR(15)      NOT NULL,
    Issue                CHAR(6)       NOT NULL,
    Status               CHAR(10)      NOT NULL,
    Name                 CHAR(70)      NOT NULL,
    ExchangeID           CHAR(6)       NOT NULL,
    SK_CompanyID         NUMERIC(11,0) NOT NULL,
    SharesOutstanding    NUMERIC(12,0) NOT NULL,
    FirstTrade           DATE          NOT NULL,
    FirstTradeOnExchange DATE          NOT NULL,
    Dividend             NUMERIC(10,2) NOT NULL,
    IsCurrent            BIT           NOT NULL,
    BatchID              NUMERIC(5,0)  NOT NULL,
    EffectiveDate        DATE          NOT NULL,
    EndDate              DATE          NOT NULL
);

CREATE TABLE dbo.DimTime (
    SK_TimeID       NUMERIC(11,0) NOT NULL PRIMARY KEY,
    TimeValue       TIME(3)       NOT NULL,
    HourID          NUMERIC(2,0)  NOT NULL,
    HourDesc        CHAR(20)      NOT NULL,
    MinuteID        NUMERIC(2,0)  NOT NULL,
    MinuteDesc      CHAR(20)      NOT NULL,
    SecondID        NUMERIC(2,0)  NOT NULL,
    SecondDesc      CHAR(20)      NOT NULL,
    MarketHoursFlag BIT           NULL,
    OfficeHoursFlag BIT           NULL
);

CREATE TABLE dbo.DimTrade (
    TradeID         NUMERIC(11,0) NOT NULL,
    SK_BrokerID     NUMERIC(11,0) NULL,
    SK_CreateDateID NUMERIC(11,0) NOT NULL,
    SK_CreateTimeID NUMERIC(11,0) NOT NULL,
    SK_CloseDateID  NUMERIC(11,0) NULL,
    SK_CloseTimeID  NUMERIC(11,0) NULL,
    Status          CHAR(10)      NOT NULL,
    Type            CHAR(12)      NOT NULL,
    CashFlag        BIT           NOT NULL,
    SK_SecurityID   NUMERIC(11,0) NOT NULL,
    SK_CompanyID    NUMERIC(11,0) NOT NULL,
    Quantity        NUMERIC(6,0)  NOT NULL,
    BidPrice        NUMERIC(8,2)  NOT NULL,
    SK_CustomerID   NUMERIC(11,0) NOT NULL,
    SK_AccountID    NUMERIC(11,0) NOT NULL,
    ExecutedBy      CHAR(64)      NOT NULL,
    TradePrice      NUMERIC(8,2)  NULL,
    Fee             NUMERIC(10,2) NULL,
    Commission      NUMERIC(10,2) NULL,
    Tax             NUMERIC(10,2) NULL,
    BatchID         NUMERIC(5,0)  NOT NULL
);

CREATE TABLE dbo.DImessages (
    MessageDateAndTime DATETIME2(3) NOT NULL,
    BatchID            NUMERIC(5,0) NOT NULL,
    MessageSource      CHAR(30)     NULL,
    MessageText        CHAR(50)     NOT NULL,
    MessageType        CHAR(12)     NOT NULL,
    MessageData        CHAR(100)    NULL
);

CREATE TABLE dbo.FactCashBalances (
    SK_CustomerID NUMERIC(11,0) NOT NULL,
    SK_AccountID  NUMERIC(11,0) NOT NULL,
    SK_DateID     NUMERIC(11,0) NOT NULL,
    Cash          NUMERIC(15,2) NOT NULL,
    BatchID       NUMERIC(5,0)  NOT NULL
);

CREATE TABLE dbo.FactHoldings (
    TradeID        NUMERIC(11,0) NOT NULL,
    CurrentTradeID NUMERIC(11,0) NOT NULL,
    SK_CustomerID  NUMERIC(11,0) NOT NULL,
    SK_AccountID   NUMERIC(11,0) NOT NULL,
    SK_SecurityID  NUMERIC(11,0) NOT NULL,
    SK_CompanyID   NUMERIC(11,0) NOT NULL,
    SK_DateID      NUMERIC(11,0) NOT NULL,
    SK_TimeID      NUMERIC(11,0) NOT NULL,
    CurrentPrice   NUMERIC(8,2)  NULL CHECK (CurrentPrice > 0),
    CurrentHolding NUMERIC(6,0)  NOT NULL,
    BatchID        NUMERIC(5,0)  NOT NULL
);

CREATE TABLE dbo.FactMarketHistory (
    SK_SecurityID        NUMERIC(11,0) NOT NULL,
    SK_CompanyID         NUMERIC(11,0) NOT NULL,
    SK_DateID            NUMERIC(11,0) NOT NULL,
    PERatio              NUMERIC(10,2) NULL,
    Yield                NUMERIC(5,2)  NOT NULL,
    FiftyTwoWeekHigh     NUMERIC(8,2)  NOT NULL,
    SK_FiftyTwoWeekHighDate NUMERIC(11,0) NOT NULL,
    FiftyTwoWeekLow      NUMERIC(8,2)  NOT NULL,
    SK_FiftyTwoWeekLowDate  NUMERIC(11,0) NOT NULL,
    ClosePrice           NUMERIC(8,2)  NOT NULL,
    DayHigh              NUMERIC(8,2)  NOT NULL,
    DayLow               NUMERIC(8,2)  NOT NULL,
    Volume               NUMERIC(12,0) NOT NULL,
    BatchID              NUMERIC(5,0)  NOT NULL
);

CREATE TABLE dbo.FactWatches (
    SK_CustomerID          NUMERIC(11,0) NOT NULL,
    SK_SecurityID          NUMERIC(11,0) NOT NULL,
    SK_DateID_DatePlaced   NUMERIC(11,0) NOT NULL,
    SK_DateID_DateRemoved  NUMERIC(11,0) NULL,
    BatchID                NUMERIC(5,0)  NOT NULL
);

CREATE TABLE dbo.Industry (
    IN_ID    CHAR(2)  NOT NULL PRIMARY KEY,
    IN_NAME  CHAR(50) NOT NULL,
    IN_SC_ID CHAR(4)  NOT NULL
);

CREATE TABLE dbo.Financial (
    SK_CompanyID      NUMERIC(11,0) NOT NULL,
    FI_YEAR           NUMERIC(4,0)  NOT NULL,
    FI_QTR            NUMERIC(1,0)  NOT NULL CHECK (FI_QTR IN (1, 2, 3, 4)),
    FI_QTR_START_DATE DATE          NOT NULL,
    FI_REVENUE        NUMERIC(15,2) NOT NULL,
    FI_NET_EARN       NUMERIC(15,2) NOT NULL,
    FI_BASIC_EPS      NUMERIC(10,2) NOT NULL,
    FI_DILUT_EPS      NUMERIC(10,2) NOT NULL,
    FI_MARGIN         NUMERIC(10,2) NOT NULL,
    FI_INVENTORY      NUMERIC(15,2) NOT NULL,
    FI_ASSETS         NUMERIC(15,2) NOT NULL,
    FI_LIABILITY      NUMERIC(15,2) NOT NULL,
    FI_OUT_BASIC      NUMERIC(12,0) NOT NULL,
    FI_OUT_DILUT      NUMERIC(12,0) NOT NULL
);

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

CREATE TABLE dbo.StatusType (
    ST_ID   CHAR(4)  NOT NULL PRIMARY KEY,
    ST_NAME CHAR(10) NOT NULL
);

CREATE TABLE dbo.TaxRate (
    TX_ID   CHAR(4)      NOT NULL PRIMARY KEY,
    TX_NAME CHAR(50)     NOT NULL,
    TX_RATE NUMERIC(6,5) NOT NULL
);

CREATE TABLE dbo.TradeType (
    TT_ID      CHAR(3)      NOT NULL PRIMARY KEY,
    TT_NAME    CHAR(12)     NOT NULL,
    TT_IS_SELL NUMERIC(1,0) NOT NULL,
    TT_IS_MRKT NUMERIC(1,0) NOT NULL
);

CREATE TABLE dbo.Audit (
    DataSet   CHAR(20)      NOT NULL,
    BatchID   NUMERIC(5,0)  NULL,
    Date      DATE          NULL,
    Attribute CHAR(50)      NOT NULL,
    Value     NUMERIC(15,0) NULL,
    DValue    NUMERIC(15,5) NULL
);

CREATE INDEX IX_DimAccount_AsOf ON dbo.DimAccount (AccountID, EffectiveDate, EndDate);
CREATE INDEX IX_DimBroker_AsOf ON dbo.DimBroker (BrokerID, EffectiveDate, EndDate);
CREATE INDEX IX_DimCompany_AsOf ON dbo.DimCompany (CompanyID, EffectiveDate, EndDate);
CREATE INDEX IX_DimCustomer_AsOf ON dbo.DimCustomer (CustomerID, EffectiveDate, EndDate);
CREATE INDEX IX_DimSecurity_AsOf ON dbo.DimSecurity (Symbol, EffectiveDate, EndDate);
CREATE INDEX IX_DimDate_DateValue ON dbo.DimDate (DateValue) INCLUDE (SK_DateID);
CREATE INDEX IX_DimTime_TimeValue ON dbo.DimTime (TimeValue) INCLUDE (SK_TimeID);
CREATE INDEX IX_DimTrade_TradeID ON dbo.DimTrade (TradeID) INCLUDE (SK_CustomerID, SK_AccountID, SK_SecurityID, SK_CompanyID, SK_CloseDateID, SK_CloseTimeID, TradePrice);
CREATE INDEX IX_FactCashBalances_AccountDate ON dbo.FactCashBalances (SK_AccountID, SK_DateID) INCLUDE (Cash);
CREATE INDEX IX_FactWatches_CustomerSecurity ON dbo.FactWatches (SK_CustomerID, SK_SecurityID, SK_DateID_DateRemoved);
