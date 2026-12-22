#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
set -euo pipefail

usage() {
    echo "Usage: ./run.sh [scale factor ...]" >&2
    echo "No scale factors defaults to sf3. Example: ./run.sh 3 6 12 24" >&2
    exit 1
}

ROOT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT_DIR"

if (( $# == 0)); then
    SCALE_FACTORS=(3)
else
    SCALE_FACTORS=("$@")
fi

for scale in "${SCALE_FACTORS[@]}"; do
    if [[ ! "$scale" =~ ^[1-9][0-9]{0,9}$ ]] ||
        (( scale < 3 || scale > 2147483647)); then
        usage
    fi
done

WARMUPS=1
MEASURED_RUNS=5

if [[ ! -f .env && -z "${MSSQL_SA_PASSWORD:-}" ]]; then
    PASSWORD_SUFFIX=$(openssl rand -hex 24)
    printf 'MSSQL_SA_PASSWORD="Aa1!%s"\n' "$PASSWORD_SUFFIX" > .env
    chmod 600 .env
fi

mkdir -p data scripts sql benchmark_results

docker compose up -d sqlserver
echo "Waiting for SQL Server..."

SQL_READY=false
for ((i=1; i<=30; i++)); do
    if bash scripts/sqlcmd.sh -l 3 -Q "SELECT 1" >/dev/null 2>&1; then
        SQL_READY=true
        break
    fi
    sleep 2
done

if [[ "$SQL_READY" != true ]]; then
    echo "ERROR: SQL Server initialization or authentication failed." >&2
    exit 1
fi
echo "SQL Server is ready."

dataset_complete() {
    local scale=$1
    local data_dir="data/sf${scale}"
    local batch file

    for batch in Batch1 Batch2 Batch3; do
        for file in BatchDate.txt Trade.txt CashTransaction.txt DailyMarket.txt HoldingHistory.txt Prospect.csv WatchHistory.txt; do
            [[ -s "$data_dir/$batch/$file" ]] || return 1
        done
    done

    for file in Date.txt Time.txt Industry.txt StatusType.txt TaxRate.txt TradeType.txt CustomerMgmt.xml HR.csv TradeHistory.txt; do
        [[ -s "$data_dir/Batch1/$file" ]] || return 1
    done

    for batch in Batch2 Batch3; do
        for file in Account.txt Customer.txt; do
            [[ -s "$data_dir/$batch/$file" ]] || return 1
        done
    done

    compgen -G "$data_dir/Batch1/FINWIRE????Q?" >/dev/null
}

wait_for_database() {
    local database=$1
    local ready=false

    echo "Waiting for database $database..."
    for ((i=1; i<=30; i++)); do
        if bash scripts/sqlcmd.sh -d "$database" -l 3 -Q "SELECT 1" >/dev/null 2>&1; then
            ready=true
            break
        fi
        sleep 2
    done

    if [[ "$ready" != true ]]; then
        echo "ERROR: Database $database failed to become available." >&2
        exit 1
    fi
}

database_exists() {
    local database=$1

    bash scripts/sqlcmd.sh -d master -h -1 -W -Q "
        SET NOCOUNT ON;
        SELECT CASE WHEN DB_ID(N'$database') IS NOT NULL THEN 1 ELSE 0 END;
    " | tr -d '[:space:]'
}

remove_database_files() {
    local database=$1

    docker compose exec -T sqlserver find /var/opt/mssql/data -maxdepth 1 -type f \
        -name "${database}*.mdf" -delete
    docker compose exec -T sqlserver find /var/opt/mssql/data -maxdepth 1 -type f \
        -name "${database}*.ldf" -delete
}

ensure_database() {
    local database=$1

    if [[ "$(database_exists "$database")" == "1" ]]; then
        echo "Reusing existing database: $database"
        wait_for_database "$database"
        return
    fi

    remove_database_files "$database"
    bash scripts/sqlcmd.sh -d master -Q "CREATE DATABASE [$database];"
    wait_for_database "$database"
}

recreate_database() {
    local database=$1

    if [[ "$(database_exists "$database")" == "1" ]]; then
        bash scripts/sqlcmd.sh -d master -Q "
            ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
        "
        bash scripts/sqlcmd.sh -d master -Q "DROP DATABASE [$database];"
    fi

    remove_database_files "$database"
    bash scripts/sqlcmd.sh -d master -Q "CREATE DATABASE [$database];"
    wait_for_database "$database"
}

reject_bad_report() {
    local scale=$1
    local report="benchmark_results/sf${scale}.csv"

    [[ -s "$report" ]] || {
        echo "ERROR: Scale factor $scale produced no timing report." >&2
        exit 1
    }
    if awk -F, '$7 == "stub" || $7 == "error" { bad = 1 } END { exit !bad }' "$report"; then
        echo "ERROR: Scale factor $scale produced a stub or failed benchmark report." >&2
        exit 1
    fi
}

for scale in "${SCALE_FACTORS[@]}"; do
    data_dir="data/sf${scale}"

    if dataset_complete "$scale"; then
        echo "Reusing existing dataset: $data_dir"
    else
        if [[ ! -f tools/digen/DIGen.jar ]]; then
            echo "ERROR: DIGen.jar not found in tools/digen/" >&2
            exit 1
        fi

        if [[ -d "$data_dir" ]]; then
            backup_dir="${data_dir}-incomplete-$(date +%Y%m%d-%H%M%S)-$$"
            echo "Incomplete dataset detected."
            echo "Moving incomplete dataset to $backup_dir"
            mv "$data_dir" "$backup_dir"
        fi

        echo "Generating TPC-DI data for scale factor $scale..."
        docker compose run --rm generator bash -ec '
            mkdir -p /tmp/digen
            cp -a /tools/. /tmp/digen/
            cd /tmp/digen

            if [[ -d PDGF && ! -d pdgf ]]; then
                mv PDGF pdgf
            fi

            java -jar DIGen.jar -o "/data/sf$1" -sf "$1"
        ' _ "$scale"

        if ! dataset_complete "$scale"; then
            echo "ERROR: Generated dataset is incomplete." >&2
            exit 1
        fi
        echo "Data generation completed successfully."
    fi

    database=$(printf 'tpcdi_%02d' "$scale")
    ensure_database "$database"
done

mkdir -p benchmark_results/runs

for ((warmup=1; warmup<=WARMUPS; warmup++)); do
    for scale in "${SCALE_FACTORS[@]}"; do
        database=$(printf 'tpcdi_%02d' "$scale")
        data_dir="data/sf${scale}"

        echo "=== Warmup $warmup/$WARMUPS: scale factor $scale ==="
        recreate_database "$database"
        bash scripts/run_etl.sh "$scale" "$data_dir" all
        reject_bad_report "$scale"

        mkdir -p "benchmark_results/runs/sf${scale}"
        cp "benchmark_results/sf${scale}.csv" \
            "benchmark_results/runs/sf${scale}/warmup-${warmup}.csv"
        cp "benchmark_results/sf${scale}.audit.csv" \
            "benchmark_results/runs/sf${scale}/warmup-${warmup}.audit.csv"
    done
done

for ((run=1; run<=MEASURED_RUNS; run++)); do
    for scale in "${SCALE_FACTORS[@]}"; do
        database=$(printf 'tpcdi_%02d' "$scale")
        data_dir="data/sf${scale}"

        echo "=== Measured run $run/$MEASURED_RUNS: scale factor $scale ==="
        recreate_database "$database"
        bash scripts/run_etl.sh "$scale" "$data_dir" all
        reject_bad_report "$scale"

        mkdir -p "benchmark_results/runs/sf${scale}"
        cp "benchmark_results/sf${scale}.csv" \
            "benchmark_results/runs/sf${scale}/run-${run}.csv"
        cp "benchmark_results/sf${scale}.audit.csv" \
            "benchmark_results/runs/sf${scale}/run-${run}.audit.csv"
    done
done

uv run --project tools/benchmark_report benchmark-report \
    --scale-factors "${SCALE_FACTORS[@]}" \
    --runs-dir benchmark_results/runs \
    --output-dir benchmark_results/plots \
    --averages-dir benchmark_results/averages
