-- Load dbo.stg_Industry.

/*
Industry
4.5.13.1 Industry is a static table: It is loaded from a file once in the Historical Load and not modified
again.
4.5.13.2 During the Historical Load, all rows and columns of the Industry.txt file are loaded into the
corresponding columns of the Industry table, with no modifications.

in staging:
CREATE TABLE dbo.stg_Industry (IN_ID varchar(2), IN_NAME varchar(50), IN_SC_ID varchar(4));

in schema:
CREATE TABLE dbo.Industry (
    IN_ID    CHAR(2)  NOT NULL PRIMARY KEY,
    IN_NAME  CHAR(50) NOT NULL,
    IN_SC_ID CHAR(4)  NOT NULL
);

*/
DECLARE @RowsWritten BIGINT;

INSERT INTO dbO.Industry(
    IN_ID,
    IN_NAME,
    IN_SC_ID
)
SELECT
    IN_ID,
    IN_NAME,
    IN_SC_ID
FROM dbo.stg_industry;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;