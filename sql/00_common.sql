CREATE OR ALTER PROCEDURE dbo.sp_LogMessage
    @MessageText char(50),
    @MessageType char(12),
    @MessageSource char(30) = NULL,
    @MessageData char(100) = NULL,
    @BatchID numeric(5,0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @BatchID = COALESCE(@BatchID, CONVERT(numeric(5,0), SESSION_CONTEXT(N'BatchID')));

    INSERT INTO dbo.DImessages (
        MessageDateAndTime, BatchID, MessageSource, MessageText, MessageType, MessageData
    )
    VALUES (SYSUTCDATETIME(), @BatchID, @MessageSource, @MessageText, @MessageType, @MessageData);
END;
GO
CREATE OR ALTER PROCEDURE dbo.sp_ReportRowCount
    @RowCount bigint
AS
BEGIN
    SET NOCOUNT ON;
    IF @RowCount IS NULL OR @RowCount < 0 OR SESSION_CONTEXT(N'RowsWritten') IS NOT NULL
        THROW 50001, 'Each table step must report one nonnegative row count.', 1;

    EXEC sys.sp_set_session_context @key=N'RowsWritten', @value=@RowCount;
END;
