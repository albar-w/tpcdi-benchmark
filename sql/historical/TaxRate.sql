-- Load dbo.stg_TaxRate.

/*
TaxRate
4.5.17.1 TaxRate is a static table: It is loaded from a file once in the Historical Load and not modified
again.
4.5.17.2 During the Historical Load, all rows and columns of the TaxRate.txt file are loaded into the
corresponding columns of the TaxRate table, with no modifications.

in staging:
CREATE TABLE dbo.stg_TaxRate (TX_ID varchar(4), TX_NAME varchar(50), TX_RATE varchar(20));
in the schema:
CREATE TABLE dbo.TaxRate (
    TX_ID   CHAR(4)      NOT NULL PRIMARY KEY,
    TX_NAME CHAR(50)     NOT NULL,
    TX_RATE NUMERIC(6,5) NOT NULL
);
*/

DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.TaxRate(
    TX_ID,
    TX_NAME,
    TX_RATE
)
SELECT 
    TX_ID,
    TX_NAME,
    CAST(TX_RATE AS NUMERIC(6,5))
FROM dbo.stg_TaxRate;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;