CREATE TABLE #StageCounts (RowsLoaded bigint NOT NULL);
CREATE TABLE #Finwire (
    Record varchar(543) NOT NULL,
    SourceSequence bigint NOT NULL);
CREATE TABLE #FinwireSequence (
    LastSequence bigint NOT NULL);
INSERT #FinwireSequence VALUES (0);
GO

CREATE PROCEDURE #ClearStaging @Drop bit = 0
AS
BEGIN
    DECLARE @sql nvarchar(max);
    SELECT @sql = STRING_AGG(CONVERT(nvarchar(max),
        CASE WHEN @Drop = 1 THEN N'DROP TABLE dbo.' ELSE N'TRUNCATE TABLE dbo.' END
        + QUOTENAME(name) + N';'), NCHAR(10))
    FROM sys.tables
    WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'stg[_]%';
    IF @sql IS NOT NULL EXEC sys.sp_executesql @sql;
    TRUNCATE TABLE #StageCounts;
    UPDATE #FinwireSequence SET LastSequence = 0;
END;
GO
