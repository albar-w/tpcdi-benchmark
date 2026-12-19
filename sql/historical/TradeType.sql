-- Load dbo.stg_TradeType.

/*
 TradeType is a static table: It is loaded from a file once in the Historical Load and not
modified again.
4.5.18.2 During the Historical Load, all rows and columns of the TradeType.txt file are loaded into the
corresponding columns of the TradeType table, with no modifications

in staging:
CREATE TABLE dbo.stg_TradeType (
    TT_ID varchar(3), TT_NAME varchar(12), TT_IS_SELL varchar(1), TT_IS_MRKT varchar(1)
);
in schema:
CREATE TABLE dbo.TradeType (
    TT_ID      CHAR(3)      NOT NULL PRIMARY KEY,
    TT_NAME    CHAR(12)     NOT NULL,
    TT_IS_SELL NUMERIC(1,0) NOT NULL,
    TT_IS_MRKT NUMERIC(1,0) NOT NULL
);
*/

DECLARE @RowsWritten BIGINT;

INSERT INTO dbo.TradeType(
    TT_ID,
    TT_NAME,
    TT_IS_SELL,
    TT_IS_MRKT
)
SELECT 
    TT_ID,
    TT_NAME,
    CAST(TT_IS_SELL AS NUMERIC(1,0)),
    CAST(TT_IS_MRKT AS NUMERIC(1,0))
FROM dbo.stg_TradeType;

SET @RowsWritten = @@ROWCOUNT;
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
