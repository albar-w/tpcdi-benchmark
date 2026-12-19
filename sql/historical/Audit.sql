-- Load batch-local audit records from dbo.stg_Audit.
/*
in the staging:
CREATE TABLE dbo.stg_Audit (
    SourceFile varchar(255), DataSet varchar(100), BatchID varchar(20), [Date] varchar(10),
    Attribute varchar(100), Value varchar(32), DValue varchar(32)
);
in the schema:
CREATE TABLE dbo.Audit (
    DataSet   CHAR(20)      NOT NULL,
    BatchID   NUMERIC(5,0)  NULL,
    Date      DATE          NULL,
    Attribute CHAR(50)      NOT NULL,
    Value     NUMERIC(15,0) NULL,
    DValue    NUMERIC(15,5) NULL
);
*/


DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.Audit (
    DataSet,
    BatchID,
    Date,
    Attribute,
    Value,
    DValue
)
SELECT 
    DataSet,
    CAST(BatchID AS NUMERIC(5,0)), 
    CAST([Date] AS DATE),
    Attribute,
    CAST(Value AS NUMERIC(15,0)),
    CAST(DValue AS NUMERIC(15,5))
FROM dbo.stg_Audit;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;