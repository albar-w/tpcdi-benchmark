-- Capture target values before the next batch can change the warehouse.
DECLARE @BatchID int = CONVERT(int, SESSION_CONTEXT(N'BatchID'));
DECLARE @BatchDate date = CONVERT(date, SESSION_CONTEXT(N'BatchDate'));
DECLARE @RowsWritten bigint;

INSERT #AuditChecks (BatchID, TableName, Attribute, Actual)
SELECT @BatchID, checks.TableName, checks.Attribute, checks.Actual
FROM (VALUES
    ('FactMarketHistory', 'DM_RECORDS', (SELECT COUNT_BIG(*) FROM dbo.FactMarketHistory WHERE BatchID = @BatchID)),
    ('FactHoldings', 'HH_RECORDS', (SELECT COUNT_BIG(*) FROM dbo.FactHoldings WHERE BatchID = @BatchID)),
    ('Prospect', 'P_RECORDS', (SELECT COUNT_BIG(*) FROM dbo.Prospect WHERE BatchID = @BatchID)),
    ('Prospect', 'P_C_MATCHING', (SELECT COUNT_BIG(*) FROM dbo.Prospect WHERE BatchID = @BatchID AND IsCustomer = 1)),
    ('FactWatches', 'WH_ACTIVE', (
        SELECT COUNT_BIG(*)
        FROM dbo.FactWatches AS w
        JOIN dbo.DimDate AS d ON d.SK_DateID = w.SK_DateID_DatePlaced
        WHERE w.BatchID = @BatchID AND (@BatchID = 1 OR d.DateValue = @BatchDate)
    )),
    ('DimTrade', 'T_NEW', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimTrade AS t
        JOIN dbo.DimDate AS d ON d.SK_DateID = t.SK_CreateDateID
        WHERE t.BatchID = @BatchID AND (@BatchID = 1 OR d.DateValue = @BatchDate)
    ))
) AS checks (TableName, Attribute, Actual);

IF @BatchID = 1
    INSERT #AuditChecks (BatchID, TableName, Attribute, Actual)
    SELECT @BatchID, 'DimBroker', 'HR_BROKERS', COUNT_BIG(*)
    FROM dbo.DimBroker WHERE BatchID = @BatchID;

INSERT #AuditChecks (BatchID, TableName, Attribute, Actual)
SELECT @BatchID, checks.TableName, checks.Attribute, alerts.Actual
FROM (VALUES
    ('DimCustomer', 'C_TIER_INV', 'Invalid customer tier'),
    ('DimTrade', 'T_InvalidCommision', 'Invalid trade commission'),
    ('DimTrade', 'T_InvalidCharge', 'Invalid trade fee')
) AS checks (TableName, Attribute, MessageText)
CROSS APPLY (
    SELECT COUNT_BIG(*) AS Actual
    FROM dbo.DImessages AS m
    WHERE m.BatchID = @BatchID AND m.MessageType = 'Alert'
        AND m.MessageSource = checks.TableName AND m.MessageText = checks.MessageText
) AS alerts;

INSERT dbo.DImessages (
    MessageDateAndTime, BatchID, MessageSource, MessageText, MessageType, MessageData
)
SELECT SYSUTCDATETIME(), BatchID, TableName, Attribute, 'Validation', CONVERT(varchar(20), Actual)
FROM #AuditChecks WHERE BatchID = @BatchID;

SET @RowsWritten = ROWCOUNT_BIG();
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
