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

INSERT #AuditChecks (BatchID, TableName, Attribute, Actual)
VALUES
    (@BatchID, 'FactCashBalances', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.FactCashBalances AS f
        WHERE f.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimCustomer AS d WHERE d.SK_CustomerID = f.SK_CustomerID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimAccount AS d WHERE d.SK_AccountID = f.SK_AccountID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_DateID))
    )),
    (@BatchID, 'FactHoldings', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.FactHoldings AS f
        WHERE f.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimCustomer AS d WHERE d.SK_CustomerID = f.SK_CustomerID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimAccount AS d WHERE d.SK_AccountID = f.SK_AccountID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimSecurity AS d WHERE d.SK_SecurityID = f.SK_SecurityID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimCompany AS d WHERE d.SK_CompanyID = f.SK_CompanyID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_DateID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimTime AS d WHERE d.SK_TimeID = f.SK_TimeID))
    )),
    (@BatchID, 'FactMarketHistory', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.FactMarketHistory AS f
        WHERE f.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimSecurity AS d WHERE d.SK_SecurityID = f.SK_SecurityID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimCompany AS d WHERE d.SK_CompanyID = f.SK_CompanyID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_DateID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_FiftyTwoWeekHighDate)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_FiftyTwoWeekLowDate))
    )),
    (@BatchID, 'FactWatches', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.FactWatches AS f
        WHERE f.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimCustomer AS d WHERE d.SK_CustomerID = f.SK_CustomerID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimSecurity AS d WHERE d.SK_SecurityID = f.SK_SecurityID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_DateID_DatePlaced)
            OR (f.SK_DateID_DateRemoved IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = f.SK_DateID_DateRemoved)))
    )),
    (@BatchID, 'DimTrade', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimTrade AS t
        WHERE t.BatchID = @BatchID
          AND ((t.SK_BrokerID IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM dbo.DimBroker AS d WHERE d.SK_BrokerID = t.SK_BrokerID))
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = t.SK_CreateDateID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimTime AS d WHERE d.SK_TimeID = t.SK_CreateTimeID)
            OR (t.SK_CloseDateID IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = t.SK_CloseDateID))
            OR (t.SK_CloseTimeID IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM dbo.DimTime AS d WHERE d.SK_TimeID = t.SK_CloseTimeID))
            OR NOT EXISTS (SELECT 1 FROM dbo.DimSecurity AS d WHERE d.SK_SecurityID = t.SK_SecurityID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimCompany AS d WHERE d.SK_CompanyID = t.SK_CompanyID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimCustomer AS d WHERE d.SK_CustomerID = t.SK_CustomerID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimAccount AS d WHERE d.SK_AccountID = t.SK_AccountID))
    )),
    (@BatchID, 'Financial', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.Financial AS f
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimCompany AS d WHERE d.SK_CompanyID = f.SK_CompanyID)
    )),
    (@BatchID, 'DimAccount', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimAccount AS d
        WHERE d.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimBroker AS b WHERE b.SK_BrokerID = d.SK_BrokerID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimCustomer AS c WHERE c.SK_CustomerID = d.SK_CustomerID))
    )),
    (@BatchID, 'DimSecurity', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimSecurity AS d
        WHERE d.BatchID = @BatchID
          AND NOT EXISTS (SELECT 1 FROM dbo.DimCompany AS c WHERE c.SK_CompanyID = d.SK_CompanyID)
    )),
    (@BatchID, 'Prospect', 'RI_ORPHANS', (
        SELECT COUNT_BIG(*)
        FROM dbo.Prospect AS p
        WHERE p.BatchID = @BatchID
          AND (NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = p.SK_RecordDateID)
            OR NOT EXISTS (SELECT 1 FROM dbo.DimDate AS d WHERE d.SK_DateID = p.SK_UpdateDateID))
    )),
    (@BatchID, 'DimCustomer', 'SCD_MULTIPLE_CURRENT', (
        SELECT COUNT_BIG(*)
        FROM (
            SELECT CustomerID
            FROM dbo.DimCustomer
            WHERE IsCurrent = 1
            GROUP BY CustomerID
            HAVING COUNT(*) > 1
        ) AS duplicates
    )),
    (@BatchID, 'DimCustomer', 'SCD_INVALID_INTERVAL', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimCustomer
        WHERE EffectiveDate >= EndDate
           OR (IsCurrent = 1 AND EndDate <> CONVERT(date, '9999-12-31'))
           OR (IsCurrent = 0 AND EndDate = CONVERT(date, '9999-12-31'))
    )),
    (@BatchID, 'DimAccount', 'SCD_MULTIPLE_CURRENT', (
        SELECT COUNT_BIG(*)
        FROM (
            SELECT AccountID
            FROM dbo.DimAccount
            WHERE IsCurrent = 1
            GROUP BY AccountID
            HAVING COUNT(*) > 1
        ) AS duplicates
    )),
    (@BatchID, 'DimAccount', 'SCD_INVALID_INTERVAL', (
        SELECT COUNT_BIG(*)
        FROM dbo.DimAccount
        WHERE EffectiveDate >= EndDate
           OR (IsCurrent = 1 AND EndDate <> CONVERT(date, '9999-12-31'))
           OR (IsCurrent = 0 AND EndDate = CONVERT(date, '9999-12-31'))
    ));

INSERT dbo.DImessages (
    MessageDateAndTime, BatchID, MessageSource, MessageText, MessageType, MessageData
)
SELECT SYSUTCDATETIME(), BatchID, TableName, Attribute, 'Validation', CONVERT(varchar(20), Actual)
FROM #AuditChecks WHERE BatchID = @BatchID;

SET @RowsWritten = ROWCOUNT_BIG();
EXEC dbo.sp_ReportRowCount @RowCount = @RowsWritten;
