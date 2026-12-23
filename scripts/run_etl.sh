#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: bash scripts/run_etl.sh SCALE DATA_DIR [1|2|3|all] [tpcdi_DATABASE]" >&2
    exit 1
}

scale=${1:-}
data_dir=${2:-}
batch_arg=${3:-all}
[[ $# -le 4 && "$scale" =~ ^[1-9][0-9]{0,9}$ && -n "$data_dir" ]] || usage
(( scale >= 3 && scale <= 2147483647 )) || usage
case "$batch_arg" in
    all) batches=(1 2 3) ;;
    1|2|3) batches=("$batch_arg") ;;
    *) usage ;;
esac
default_database=$(printf 'tpcdi_%02d' "$scale")
database=${4:-$default_database}
[[ "$database" =~ ^tpcdi_[a-zA-Z0-9_]{1,120}$ ]] || usage

data_dir=$(cd -- "$data_dir" && pwd -P)
cd -- "$(dirname -- "$0")/.."
data_root=$(cd data && pwd -P)
if [[ "$data_dir" != "$data_root/"* && "$data_dir" != "$data_root" ]]; then
    echo "ERROR: DATA_DIR must be inside the repository's data/ mount." >&2
    exit 1
fi
server_dir="/data${data_dir#"$data_root"}"

waves=(
    "DimDate DimTime StatusType TaxRate TradeType Industry Prospect"
    "DimBroker DimCustomer DimCompany"
    "DimAccount DimSecurity Financial ProspectIsCustomerUpd"
    "FactMarketHistory DimTrade FactCashBalances FactWatches"
    "FactHoldings"
    "Audit DImessages"
)
cdc_tables=(DailyMarket Trade CashTransaction HoldingHistory WatchHistory)
historical_tables=(Date Time StatusType TaxRate TradeType Industry TradeHistory)

emit_load() {
    local file=$1 table=$2 format=${3:-pipe} line='' row_end='0x0a'
    local path="$data_dir/Batch$batch/$file" server_path="$server_dir/Batch$batch/$file"
    if [[ ! -f "$path" || ! -r "$path" ]]; then
        echo "ERROR: Cannot read $path" >&2
        return 1
    fi
    if [[ ! "$server_path" =~ ^/[a-zA-Z0-9_./\ -]+$ ]]; then
        echo "ERROR: Unsupported characters in DIGen path: $server_path" >&2
        return 1
    fi
    if [[ "$format" == xml ]]; then
        printf "EXEC #LoadCustomerMgmt N'%s';\n" "$server_path"
        return
    fi
    if [[ "$table" == '#Finwire' ]]; then
    printf "EXEC #LoadFinwire N'%s';\n" "$server_path"
    return
    fi
    IFS= read -r line < "$path" || [[ -z "$line" ]] || {
        echo "ERROR: Missing line ending in $path" >&2
        return 1
    }
    [[ "$line" != *$'\r' ]] || row_end='0x0d0a'
    if [[ "$format" == audit ]]; then
        printf "EXEC #LoadAuditFile N'%s', '%s', '%s';\n" "$server_path" "$file" "$row_end"
    else
        printf "EXEC #LoadFile N'%s', N'%s', '%s', '%s';\n" "$server_path" "$table" "$row_end" "$format"
    fi
}

emit_staging() {
    local LC_ALL=C
    local table path cdc_suffix=''
    emit_load BatchDate.txt stg_BatchDate
    emit_load Prospect.csv stg_Prospect csv
    if [[ "$batch" == 1 ]]; then
        cdc_suffix='_Historical'
        for table in "${historical_tables[@]}"; do
            emit_load "$table.txt" "stg_$table"
        done
        emit_load HR.csv stg_HR csv
        emit_load CustomerMgmt.xml stg_CustomerMgmt xml
        local finwire=("$data_dir"/Batch1/FINWIRE[0-9][0-9][0-9][0-9]Q[1-4])
        if (( ${#finwire[@]} == 0 )); then
            echo "ERROR: No FINWIRE files in $data_dir/Batch1" >&2
            return 1
        fi
        for path in "${finwire[@]}"; do
            emit_load "${path##*/}" '#Finwire' fixed
        done
        echo 'EXEC #ParseFinwire;'
    else
        emit_load Account.txt stg_Account
        emit_load Customer.txt stg_Customer
    fi
    for table in "${cdc_tables[@]}"; do
        emit_load "$table.txt" "stg_$table$cdc_suffix"
    done
    for path in "$data_dir/Batch$batch/"*_audit.csv; do
        emit_load "${path##*/}" stg_Audit audit
    done
}

emit_run() {
    local batch directory wave table status first_line
    cat <<'SQL'
:ON ERROR EXIT
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
GO
:r /sql/staging/init.sql
:r /sql/benchmark.sql
EXEC #StartMetric 'run';
GO
SQL
    if [[ "${batches[0]}" == 1 ]]; then
        echo "EXEC #StartMetric 'reset'; BEGIN TRANSACTION;"
        for wave in "${waves[@]}"; do
            for table in $wave; do
                # This exception only exists because we need to break the circular dependency.
                if [[ "$table" != "ProspectIsCustomerUpd" ]]; then
                    printf 'DROP TABLE IF EXISTS dbo.%s;\n' "$table"
                fi
            done
        done
        cat <<'SQL'
EXEC #ClearStaging @Drop=1;
GO
:r /sql/schema/create_tables.sql
GO
:r /sql/staging/create_tables.sql
GO
:r /sql/00_common.sql
GO
COMMIT TRANSACTION;
EXEC #FinishMetric 'reset';
GO
SQL
    fi
    echo ':r /sql/staging/load.sql'

    for batch in "${batches[@]}"; do
        directory=incremental
        [[ "$batch" != 1 ]] || directory=historical
        printf "RAISERROR(N'Batch %s: staging and running SQL steps', 0, 1) WITH NOWAIT;\n" "$batch"
        printf "EXEC #StartMetric 'batch', %s;\nBEGIN TRANSACTION;\n" "$batch"
        printf "EXEC #StartMetric 'staging', %s;\nEXEC #ClearStaging;\n" "$batch"
        emit_staging
        printf "EXEC #ExportStagingTableCounts %s;\n" "$batch"
        printf "EXEC #SetBatchContext %s, %s;\n" "$scale" "$batch"
        printf "EXEC #FinishMetric 'staging', %s;\nEXEC #StartMetric 'transform', %s;\nGO\n" "$batch" "$batch"
        for wave in "${waves[@]}"; do
            for table in $wave; do
                IFS= read -r first_line < "sql/$directory/$table.sql"
                status=ok
                [[ "${first_line%$'\r'}" != '-- ETL STUB' ]] || status=stub
                printf "EXEC #StartMetric 'table', %s, N'%s';\nGO\n" "$batch" "$table"
                printf ':r /sql/%s/%s.sql\nGO\n' "$directory" "$table"
                printf "EXEC #FinishMetric 'table', %s, N'%s', '%s';\nGO\n" "$batch" "$table" "$status"
            done
        done
        printf "EXEC #FinishMetric 'transform', %s;\nCOMMIT TRANSACTION;\n" "$batch"
        printf "EXEC #FinishMetric 'batch', %s;\nGO\n" "$batch"
    done
    printf "EXEC #FinishMetric 'run';\nGO\n:r /sql/validation/reconcile.sql\nGO\nEXEC #ExportMetrics %s;\nGO\n" "$scale"
}

shopt -s nullglob
mkdir -p benchmark_results
report_name="sf$scale"
[[ "$database" == "$default_database" ]] || report_name="$database"
[[ "$batch_arg" == all ]] || report_name+="_batch$batch_arg"
report="benchmark_results/$report_name.csv"
audit_report="benchmark_results/$report_name.audit.csv"
sql_input=$(mktemp)
report_tmp=''
audit_tmp=''
trap 'rm -f -- "$sql_input" "$report_tmp" "$audit_tmp"' EXIT
report_tmp=$(mktemp "$report.XXXXXX")
audit_tmp=$(mktemp "$audit_report.XXXXXX")
emit_run > "$sql_input"

if ! bash scripts/sqlcmd.sh -d "$database" -h -1 -W -w 256 < "$sql_input" |
    awk -v audit="$audit_tmp" '
        BEGIN {
            print "scale_factor,batch_id,phase,table_name,elapsed_ms,row_count,status,validation"
            print "batch_id,table_name,attribute,expected,actual,result" > audit
        }
        /^TPCDI_AUDIT:/ { sub(/^TPCDI_AUDIT:/, ""); print > audit }
        /^TPCDI:/ { sub(/^TPCDI:/, ""); print; if ($0 ~ /,,run,/) complete = 1 }
        END { if (!complete) exit 1 }
    ' > "$report_tmp"; then
    echo "ERROR: ETL failed; reports were not updated." >&2
    exit 1
fi

mv -f -- "$report_tmp" "$report"
mv -f -- "$audit_tmp" "$audit_report"
echo "Timing report: $report"
echo "Audit checks: $audit_report"
if grep -q ',,run,.*,stub,' "$report"; then
    echo 'Scaffold run only: stubbed transformations did not load the warehouse.'
fi
if grep -q ',non_validated$' "$report"; then
    echo "WARNING: Audit checks did not pass; timings were retained. See $audit_report." >&2
fi
