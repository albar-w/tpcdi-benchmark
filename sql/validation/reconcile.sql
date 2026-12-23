-- Compare all captured batches outside the measured interval.
UPDATE c
SET Expected = 0,
    Result = CASE WHEN c.Actual = 0 THEN 'pass' ELSE 'mismatch' END
FROM #AuditChecks AS c
WHERE c.Attribute IN ('RI_ORPHANS', 'SCD_MULTIPLE_CURRENT', 'SCD_INVALID_INTERVAL');

UPDATE c
SET Expected = a.Expected,
    Result = CASE
        WHEN a.Matches = 0 THEN 'missing_expected'
        WHEN a.Matches > 1 THEN 'duplicate_expected'
        WHEN a.Expected IS NULL THEN 'missing_expected'
        WHEN a.Expected <> c.Actual THEN 'mismatch'
        ELSE 'pass'
    END
FROM #AuditChecks AS c
CROSS APPLY (
    SELECT COUNT_BIG(*) AS Matches, MAX(Value) AS Expected
    FROM dbo.Audit
    WHERE BatchID = c.BatchID AND DataSet = c.TableName AND Attribute = c.Attribute AND [Date] IS NULL
) AS a
WHERE c.Attribute NOT IN ('RI_ORPHANS', 'SCD_MULTIPLE_CURRENT', 'SCD_INVALID_INTERVAL');

UPDATE t
SET Validation = CASE WHEN checks.Failures = 0 THEN 'validated' ELSE 'non_validated' END
FROM #Timing AS t
CROSS APPLY (
    SELECT COUNT(*) AS Checks, SUM(CASE WHEN c.Result <> 'pass' THEN 1 ELSE 0 END) AS Failures
    FROM #AuditChecks AS c
    WHERE t.Phase = 'run'
       OR (t.BatchID = c.BatchID AND (t.Phase = 'batch' OR (t.Phase = 'table' AND t.TableName = c.TableName)))
) AS checks
WHERE checks.Checks > 0 AND t.Status <> 'stub';

SELECT CONCAT('TPCDI_AUDIT:', BatchID, ',', TableName, ',', Attribute, ',', Expected, ',', Actual, ',', Result)
FROM #AuditChecks
ORDER BY BatchID, TableName, Attribute;
