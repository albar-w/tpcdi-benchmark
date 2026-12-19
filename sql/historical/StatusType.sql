-- Load dbo.stg_StatusType.

/*
StatusType
4.5.16.1 StatusType is a static table: It is loaded from a file once in the Historical Load and not
modified again.
4.5.16.2 During the Historical Load, all rows and columns of the StatusType.txt file are loaded into the
corresponding columns of the StatusType table, with no modifications.

en el schema:
CREATE TABLE dbo.StatusType (
    ST_ID   CHAR(4)  NOT NULL PRIMARY KEY,
    ST_NAME CHAR(10) NOT NULL
);

en staging:
CREATE TABLE dbo.stg_StatusType (ST_ID varchar(4), ST_NAME varchar(10));
*/
DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.StatusType(
    ST_ID,
    ST_NAME
)
SELECT ST_ID,
    ST_NAME
FROM dbo.stg_StatusType;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
