-- Load batch-local audit records from dbo.stg_Audit.
/*
Same code as in the historical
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