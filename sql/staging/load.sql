CREATE PROCEDURE #LoadFile
    @Path nvarchar(4000), @TableName sysname, @RowEnd varchar(8),
    @Format varchar(8) = 'pipe', @FirstRow int = 1
AS
BEGIN
    DECLARE @rows bigint;
    DECLARE @sql nvarchar(max) = N'BULK INSERT '
        + IIF(LEFT(@TableName, 1) = '#', N'', N'dbo.') + QUOTENAME(@TableName)
        + N' FROM N''' + REPLACE(@Path, N'''', N'''''') + N''' WITH (TABLOCK, KEEPNULLS, MAXERRORS=0, '
        + N'ROWTERMINATOR=''' + @RowEnd + N''', FIRSTROW=' + CONVERT(varchar(11), @FirstRow)
        + CASE @Format
              WHEN 'csv' THEN N', FORMAT=''CSV'''
              WHEN 'pipe' THEN N', FIELDTERMINATOR=''|'''
              ELSE N''
          END
        + N'); SET @rows = ROWCOUNT_BIG();';

    BEGIN TRY
        EXEC sys.sp_executesql @sql, N'@rows bigint OUTPUT', @rows OUTPUT;
    END TRY
    BEGIN CATCH
        DECLARE @error nvarchar(2048) = CONCAT(@Path, N' -> ', @TableName, N': ', ERROR_MESSAGE());
        THROW 50003, @error, 1;
    END CATCH;
    INSERT #StageCounts (RowsLoaded) VALUES (@rows);
END;
GO
CREATE PROCEDURE #LoadFinwire
    @Path nvarchar(4000)
AS
BEGIN
    DECLARE @FileContent varchar(max);
    DECLARE @Offset bigint;
    DECLARE @rows bigint;

    SELECT @Offset = LastSequence
    FROM #FinwireSequence;
    DECLARE @sql nvarchar(max) =
        N'SELECT @FileContent = BulkColumn
          FROM OPENROWSET(
              BULK N''' +
              REPLACE(@Path, N'''', N'''''') +
              N''', SINGLE_CLOB
          ) AS src;';

    EXEC sys.sp_executesql
        @sql,
        N'@FileContent varchar(max) OUTPUT',
        @FileContent OUTPUT;
    ;WITH Lines AS (
        SELECT
            value,
            ordinal,
            MAX(ordinal) OVER () AS LastOrdinal
        FROM STRING_SPLIT(@FileContent, CHAR(10), 1)
    )
    INSERT #Finwire (Record, SourceSequence)
    SELECT
        CASE
            WHEN ASCII(RIGHT(value, 1)) = 13
                THEN LEFT(value, LEN(value) - 1)
            ELSE value
        END,
        @Offset + ordinal
    FROM Lines
    WHERE NOT (
        DATALENGTH(value) = 0
        AND ordinal = LastOrdinal
    );

    SET @rows = ROWCOUNT_BIG();
    UPDATE #FinwireSequence
    SET LastSequence = @Offset + @rows;
    INSERT #StageCounts (RowsLoaded)
    VALUES (@rows);
END;
GO
CREATE PROCEDURE #LoadAuditFile
    @Path nvarchar(4000), @FileName varchar(255), @RowEnd varchar(8)
AS
BEGIN
    SELECT TOP (0) DataSet, BatchID, [Date], Attribute, Value, DValue
    INTO #AuditFile FROM dbo.stg_Audit;
    EXEC #LoadFile @Path, N'#AuditFile', @RowEnd, 'csv', 2;
    INSERT dbo.stg_Audit SELECT @FileName, DataSet, BatchID, [Date], Attribute, Value, DValue FROM #AuditFile;
END;
GO
CREATE PROCEDURE #ParseFinwire
AS
BEGIN
    IF EXISTS (
        SELECT 1 FROM #Finwire
        WHERE CASE
            WHEN SUBSTRING(Record, 16, 3) = 'CMP' AND DATALENGTH(Record) = 543 THEN 1
            WHEN SUBSTRING(Record, 16, 3) = 'SEC' AND DATALENGTH(Record) IN (170, 220) THEN 1
            WHEN SUBSTRING(Record, 16, 3) = 'FIN' AND DATALENGTH(Record) IN (196, 246) THEN 1
            ELSE 0
        END = 0
    )
        THROW 50004, 'Invalid FINWIRE record type or width.', 1;

    INSERT dbo.stg_FINWIRE_CMP
    SELECT SUBSTRING(Record, 1, 15), 'CMP', NULLIF(TRIM(SUBSTRING(Record, 19, 60)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 79, 10)), ''), NULLIF(TRIM(SUBSTRING(Record, 89, 4)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 93, 2)), ''), NULLIF(TRIM(SUBSTRING(Record, 95, 4)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 99, 8)), ''), NULLIF(TRIM(SUBSTRING(Record, 107, 80)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 187, 80)), ''), NULLIF(TRIM(SUBSTRING(Record, 267, 12)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 279, 25)), ''), NULLIF(TRIM(SUBSTRING(Record, 304, 20)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 324, 24)), ''), NULLIF(TRIM(SUBSTRING(Record, 348, 46)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 394, 150)), ''),
    SourceSequence
    FROM #Finwire WHERE SUBSTRING(Record, 16, 3) = 'CMP';

    INSERT dbo.stg_FINWIRE_SEC
    SELECT SUBSTRING(Record, 1, 15), 'SEC', NULLIF(TRIM(SUBSTRING(Record, 19, 15)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 34, 6)), ''), NULLIF(TRIM(SUBSTRING(Record, 40, 4)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 44, 70)), ''), NULLIF(TRIM(SUBSTRING(Record, 114, 6)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 120, 13)), ''), NULLIF(TRIM(SUBSTRING(Record, 133, 8)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 141, 8)), ''), NULLIF(TRIM(SUBSTRING(Record, 149, 12)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 161, 60)), ''),
    SourceSequence
    FROM #Finwire WHERE SUBSTRING(Record, 16, 3) = 'SEC';

    INSERT dbo.stg_FINWIRE_FIN
    SELECT SUBSTRING(Record, 1, 15), 'FIN', NULLIF(TRIM(SUBSTRING(Record, 19, 4)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 23, 1)), ''), NULLIF(TRIM(SUBSTRING(Record, 24, 8)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 32, 8)), ''), NULLIF(TRIM(SUBSTRING(Record, 40, 17)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 57, 17)), ''), NULLIF(TRIM(SUBSTRING(Record, 74, 12)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 86, 12)), ''), NULLIF(TRIM(SUBSTRING(Record, 98, 12)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 110, 17)), ''), NULLIF(TRIM(SUBSTRING(Record, 127, 17)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 144, 17)), ''), NULLIF(TRIM(SUBSTRING(Record, 161, 13)), ''),
        NULLIF(TRIM(SUBSTRING(Record, 174, 13)), ''), NULLIF(TRIM(SUBSTRING(Record, 187, 60)), ''),
    SourceSequence
    FROM #Finwire WHERE SUBSTRING(Record, 16, 3) = 'FIN';
    TRUNCATE TABLE #Finwire;
END;
GO
CREATE PROCEDURE #LoadCustomerMgmt @Path nvarchar(4000)
AS
BEGIN
    DECLARE @document xml, @rows bigint;
    DECLARE @sql nvarchar(max) = N'SELECT @document = CONVERT(xml, BulkColumn) FROM OPENROWSET(BULK N'''
        + REPLACE(@Path, N'''', N'''''') + N''', SINGLE_BLOB) AS src;';
    EXEC sys.sp_executesql @sql, N'@document xml OUTPUT', @document OUTPUT;

    -- Keep the XML reader serial to capture document order for tied action timestamps.
    WITH XMLNAMESPACES ('http://www.tpc.org/tpc-di' AS tpcdi)
    INSERT dbo.stg_CustomerMgmt (ActionOrdinal, ActionType, ActionTS, ActionXml)
    SELECT ROW_NUMBER() OVER (ORDER BY (SELECT NULL)),
        A.Node.value('(@ActionType)[1]', 'varchar(16)'),
        A.Node.value('(@ActionTS)[1]', 'datetime2(3)'),
        A.Node.query('.')
    FROM @document.nodes('/tpcdi:Actions/tpcdi:Action') AS A(Node)
    OPTION (MAXDOP 1);

    SET @rows = ROWCOUNT_BIG();
    IF @rows = 0 THROW 50005, 'CustomerMgmt.xml contains no actions.', 1;
    INSERT #StageCounts (RowsLoaded) VALUES (@rows);
END;
GO
CREATE PROCEDURE #SetBatchContext @ScaleFactor int, @BatchID int
AS
BEGIN
    DECLARE @batchDate varchar(10);
    IF (SELECT COUNT_BIG(*) FROM dbo.stg_BatchDate) <> 1
        THROW 50006, 'BatchDate.txt must contain exactly one date.', 1;

    SELECT @batchDate = BatchDate FROM dbo.stg_BatchDate;
    IF TRY_CONVERT(date, @batchDate, 23) IS NULL
        THROW 50007, 'Invalid date in BatchDate.txt.', 1;

    EXEC sys.sp_set_session_context @key=N'ScaleFactor', @value=@ScaleFactor;
    EXEC sys.sp_set_session_context @key=N'BatchID', @value=@BatchID;
    EXEC sys.sp_set_session_context @key=N'BatchDate', @value=@batchDate;
END;
GO
