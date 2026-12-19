
-- Load dbo.stg_Time (source time keys are supplied).

/*
DimTime is a static table: It is loaded from a file once in the Historical Load and not modified
again.
During the Historical Load, all rows and columns of the Time.txt file must be loaded into the
corresponding columns of the DimTime table, with no modifications.

in the staging:

CREATE TABLE dbo.stg_Time (
    TimeID varchar(20), TimeValue varchar(16), HourID varchar(20), HourDesc varchar(20),
    MinuteID varchar(20), MinuteDesc varchar(20), SecondID varchar(20), SecondDesc varchar(20),
    MarketHoursFlag varchar(5), OfficeHoursFlag varchar(5)
);

in the schema:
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


*/

DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.DimTime (
    SK_TimeID,
    TimeValue,
    HourID,
    HourDesc,
    MinuteID,
    MinuteDesc,
    SecondID,
    SecondDesc,
    MarketHoursFlag,
    OfficeHoursFlag
)

SELECT 
    CAST(TimeID AS NUMERIC(11)),
    CAST(TimeValue AS TIME(3)),
    CAST(HourID AS NUMERIC(2,0)),
    HourDesc,
    CAST(MinuteID AS NUMERIC(2,0)),
    MinuteDesc,
    CAST(SecondID AS NUMERIC(2,0)),
    SecondDesc,
    CAST(MarketHoursFlag AS BIT),
    CAST(OfficeHoursFlag AS BIT)
FROM dbo.stg_Time;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;