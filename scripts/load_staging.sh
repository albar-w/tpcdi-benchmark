#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: bash scripts/load_staging.sh SCALE DATA_DIR [1|2|3] [tpcdi_DATABASE]" >&2
    exit 1
}

scale=${1:-}
data_dir=${2:-}
batch=${3:-1}
[[ $# -le 4 && "$scale" =~ ^[1-9][0-9]{0,9}$ && -n "$data_dir" ]] || usage
(( scale >= 3 && scale <= 2147483647 )) || usage
[[ "$batch" =~ ^[123]$ ]] || usage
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

emit_script() {
    cat <<'SQL'
:ON ERROR EXIT
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
GO
:r /sql/staging/init.sql
GO
BEGIN TRANSACTION;
EXEC #ClearStaging @Drop=1;
GO
:r /sql/staging/create_tables.sql
GO
:r /sql/staging/load.sql
GO
SQL
    emit_staging
    cat <<'SQL'
COMMIT TRANSACTION;
GO
SELECT CONCAT('TPCDI_STAGING:', t.name, ',', SUM(p.rows)) AS staging_table_row_count
FROM sys.tables AS t
JOIN sys.partitions AS p
    ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.schema_id = SCHEMA_ID('dbo') AND t.name LIKE 'stg[_]%'
GROUP BY t.name
ORDER BY t.name;
GO
SQL
}

shopt -s nullglob
sql_input=$(mktemp)
counts_tmp=$(mktemp)
trap 'rm -f -- "$sql_input" "$counts_tmp"' EXIT
emit_script > "$sql_input"

bash scripts/sqlcmd.sh -d "$database" -h -1 -W -w 256 < "$sql_input" |
      awk '/^TPCDI_STAGING:/ {
          sub(/^TPCDI_STAGING:/, "")
          print
      }' > "$counts_tmp"

if [[ -s "$counts_tmp" ]]; then
      counts_dir="benchmark_results/staging"
      mkdir -p "$counts_dir"
      counts_file="$counts_dir/sf${scale}_batch${batch}.csv"
      {
          echo "batch_id,table_name,row_count"
          awk -v batch="$batch" 'BEGIN { FS = "," } {
              if (NF >= 2) print batch "," $1 "," $2
          }' "$counts_tmp"
      } > "$counts_file"
      echo "Staging counts written to $counts_file."
fi
echo "Staging loaded from Batch$batch into $database."
