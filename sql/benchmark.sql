CREATE TABLE #Timing (
    MetricID int IDENTITY PRIMARY KEY,
    BatchID int NOT NULL,
    Phase varchar(16) NOT NULL,
    TableName sysname NOT NULL,
    StartedAt datetime2(7) NOT NULL DEFAULT SYSUTCDATETIME(),
    ElapsedUs bigint NULL,
    RowsAffected bigint NULL,
    Status varchar(4) NOT NULL DEFAULT 'ok',
    Validation varchar(13) NOT NULL DEFAULT 'not_checked'
);
CREATE TABLE #AuditChecks (
    BatchID int NOT NULL,
    TableName sysname NOT NULL,
    Attribute varchar(50) NOT NULL,
    Actual bigint NOT NULL,
    Expected bigint NULL,
    Result varchar(20) NULL,
    PRIMARY KEY (BatchID, TableName, Attribute)
);
GO
CREATE PROCEDURE #StartMetric
    @Phase varchar(12), @BatchID int = 0, @TableName sysname = N''
AS
    INSERT #Timing (BatchID, Phase, TableName) VALUES (@BatchID, @Phase, @TableName);
GO
CREATE PROCEDURE #FinishMetric
    @Phase varchar(12), @BatchID int = 0, @TableName sysname = N'', @Status varchar(4) = 'ok'
AS
BEGIN
    DECLARE @finished datetime2(7) = SYSUTCDATETIME(), @rows bigint;

    IF @Phase = 'table'
    BEGIN
        SET @rows = CONVERT(bigint, SESSION_CONTEXT(N'RowsWritten'));
        IF @rows IS NULL
        BEGIN
            IF @TableName <> N'ProspectIsCustomerUpd' -- This only updates some rows, breaking a circular dependency.
            BEGIN
                DECLARE @error nvarchar(2048) = N'Missing row count for ' + @TableName;
                THROW 50002, @error, 1;
            END;
        END;
        EXEC sys.sp_set_session_context @key=N'RowsWritten', @value=NULL;
    END;
    IF @Phase = 'staging'
        SELECT @rows = SUM(RowsLoaded) FROM #StageCounts;
    IF @Phase IN ('transform', 'batch', 'run') AND EXISTS (
        SELECT 1 FROM #Timing WHERE Status = 'stub' AND (@BatchID = 0 OR BatchID = @BatchID)
    )
        SET @Status = 'stub';

    UPDATE #Timing
    SET ElapsedUs = DATEDIFF_BIG(microsecond, StartedAt, @finished), RowsAffected = @rows, Status = @Status
    WHERE BatchID = @BatchID AND Phase = @Phase AND TableName = @TableName;
END;
GO
CREATE PROCEDURE #ExportMetrics @ScaleFactor int
AS
    SELECT CONCAT('TPCDI:', @ScaleFactor, ',', NULLIF(BatchID, 0), ',', Phase, ',', TableName, ',',
                  CONVERT(decimal(19,3), ElapsedUs / 1000.0), ',', RowsAffected, ',', Status, ',', Validation)
    FROM #Timing
    ORDER BY MetricID;
GO

CREATE PROCEDURE #ExportStagingTableCounts @BatchID int
AS
    INSERT #Timing (BatchID, Phase, TableName, ElapsedUs, RowsAffected, Status, Validation)
    SELECT @BatchID, 'staging_table', t.name, 0,
           SUM(p.rows), 'ok', 'not_checked'
    FROM sys.tables AS t
    JOIN sys.partitions AS p
      ON p.object_id = t.object_id AND p.index_id IN (0, 1)
    WHERE t.schema_id = SCHEMA_ID('dbo') AND t.name LIKE 'stg[_]%'
    GROUP BY t.name;
GO
