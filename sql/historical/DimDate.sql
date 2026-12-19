-- Load dbo.stg_Date (source date keys are supplied).

/*
DimDate
4.5.5.1 DimDate is a static table: It is loaded from the Date.txt in the Historical Load and not modified again.
4.5.5.2 During the Historical Load, all rows and columns of the Date.txt file must be loaded into the corresponding columns of the DimDate table, with no modifications.

in the staging:
CREATE TABLE dbo.stg_Date (
    DateID varchar(20), DateValue varchar(10), DateDesc varchar(30),
    CalendarYearID varchar(20), CalendarYearDesc varchar(30), CalendarQtrID varchar(20),
    CalendarQtrDesc varchar(30), CalendarMonthID varchar(20), CalendarMonthDesc varchar(30),
    CalendarWeekID varchar(20), CalendarWeekDesc varchar(30), DayOfWeekNum varchar(20),
    DayOfWeekDesc varchar(20), FiscalYearID varchar(20), FiscalYearDesc varchar(30),
    FiscalQtrID varchar(20), FiscalQtrDesc varchar(30), HolidayFlag varchar(5)
);

in the schema:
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
*/

DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.DimDate (
    SK_DateID,
    DateValue,
    DateDesc,
    CalendarYearID,
    CalendarYearDesc,
    CalendarQtrID,
    CalendarQtrDesc,
    CalendarMonthID,
    CalendarMonthDesc,
    CalendarWeekID,
    CalendarWeekDesc,
    DayOfWeekNum,
    DayOfWeekDesc,
    FiscalYearID,
    FiscalYearDesc,
    FiscalQtrID,
    FiscalQtrDesc,
    HolidayFlag
)
SELECT
    CAST(DateID AS NUMERIC(11,0)),
    CONVERT(DATE, DateValue, 23),
    DateDesc,
    CAST(CalendarYearID AS NUMERIC(4,0)),
    CalendarYearDesc,
    CAST(CalendarQtrID AS NUMERIC(5,0)),
    CalendarQtrDesc,
    CAST(CalendarMonthID AS NUMERIC(6,0)),
    CalendarMonthDesc,
    CAST(CalendarWeekID AS NUMERIC(6,0)),
    CalendarWeekDesc,
    CAST(DayOfWeekNum AS NUMERIC(1,0)),
    DayOfWeekDesc,
    CAST(FiscalYearID AS NUMERIC(4,0)),
    FiscalYearDesc,
    CAST(FiscalQtrID AS NUMERIC(5,0)),
    FiscalQtrDesc,
    CAST(HolidayFlag AS BIT)
FROM dbo.stg_Date;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
