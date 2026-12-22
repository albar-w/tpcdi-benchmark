#!/usr/bin/env bash
# Requires a running Compose SQL Server and data/sf3 from DIGen.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."

database="tpcdi_test_${BASHPID}_${RANDOM}"
report="benchmark_results/${database}_batch1.csv"
bash scripts/sqlcmd.sh -Q "CREATE DATABASE [$database]"
cleanup() {
    bash scripts/sqlcmd.sh -d master -Q "DROP DATABASE [$database]"
    rm -f -- "$report" "benchmark_results/${database}_batch1.audit.csv" \
        "benchmark_results/${database}_batch3.csv" "benchmark_results/${database}_batch3.audit.csv"
}
trap cleanup EXIT

bash scripts/run_etl.sh 3 data/sf3 1 "$database"
bash scripts/sqlcmd.sh -d "$database" <<'SQL'
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
IF NOT EXISTS (SELECT 1 FROM dbo.stg_Trade WHERE CDC_FLAG IS NULL AND CDC_DSN IS NULL)
    THROW 50100, 'Historical trades did not stage without CDC fields.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.stg_Prospect WHERE Employer='Toys "R" Us')
    THROW 50101, 'CSV quoting was not preserved.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_CMP)
    OR NOT EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_SEC)
    OR NOT EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_FIN)
    THROW 50102, 'FINWIRE records were not split into all three layouts.', 1;
IF NOT EXISTS (
    SELECT 1 FROM dbo.DImessages
    WHERE BatchID=1 AND MessageType='Validation' AND MessageText='DM_RECORDS'
)
    THROW 50106, 'Historical validation did not capture warehouse counts.', 1;
EXEC dbo.sp_LogMessage @MessageText='incremental preservation check', @MessageType='Status', @BatchID=1;
SQL

bash scripts/sqlcmd.sh -d "$database" <<'SQL'
SET NOCOUNT ON;
:r /sql/benchmark.sql
INSERT #Timing (BatchID, Phase, TableName, ElapsedUs)
VALUES (1, 'table', 'FactMarketHistory', 100),
       (1, 'table', 'FactHoldings', 100),
       (1, 'batch', '', 100), (0, 'run', '', 100);
INSERT #AuditChecks (BatchID, TableName, Attribute, Actual)
SELECT BatchID, DataSet, Attribute, [Value] + CASE WHEN Attribute = 'DM_RECORDS' THEN 1 ELSE 0 END
FROM dbo.Audit WHERE BatchID = 1 AND Attribute IN ('DM_RECORDS', 'HH_RECORDS');
:r /sql/validation/reconcile.sql
IF NOT EXISTS (SELECT 1 FROM #AuditChecks WHERE Attribute = 'DM_RECORDS' AND Result = 'mismatch')
    OR EXISTS (SELECT 1 FROM #Timing WHERE
        Validation <> CASE WHEN TableName = 'FactHoldings' THEN 'validated' ELSE 'non_validated' END
        OR ElapsedUs <> 100 OR Status <> 'ok')
    THROW 50107, 'A count mismatch should flag only the affected table, batch and run without changing timing.', 1;
SQL

diff -u \
    <(awk -F'"' '/<TPCDI:Action / { print ++ordinal "," $2 "," $4 }' data/sf3/Batch1/CustomerMgmt.xml) \
    <(bash scripts/sqlcmd.sh -d "$database" -h -1 -W -Q "
        SET NOCOUNT ON;
        SELECT CONCAT(ActionOrdinal, ',', ActionType, ',', CONVERT(varchar(19), ActionTS, 126))
        FROM dbo.stg_CustomerMgmt ORDER BY ActionOrdinal;")

awk -F, '
    $3 == "table" && $4 == "DimTrade" { trade = NR }
    $3 == "table" && $4 == "FactHoldings" { holdings = NR }
    $3 == "staging" && $6 > 0 { staged = 1 }
    END { if (!(staged && trade && trade < holdings)) exit 1 }
' "$report"

bash scripts/run_etl.sh 3 data/sf3 3 "$database"
bash scripts/sqlcmd.sh -d "$database" <<'SQL'
IF EXISTS (SELECT 1 FROM dbo.stg_CustomerMgmt) OR EXISTS (SELECT 1 FROM dbo.stg_FINWIRE_CMP)
    THROW 50103, 'Historical staging leaked into the incremental batch.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.stg_Trade WHERE CDC_FLAG IS NOT NULL AND CDC_DSN IS NOT NULL)
    THROW 50104, 'Incremental trades did not retain CDC fields.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.DImessages WHERE BatchID=1 AND MessageText='incremental preservation check')
    THROW 50105, 'Incremental run lost previously committed warehouse data.', 1;
SQL
