#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
set -e

SCALE=${1:-3}
MODE=${2:-}

if [[ ! "$SCALE" =~ ^[1-9][0-9]{0,9}$ || ( -n "$MODE" && "$MODE" != "--etl" ) ]] ||
    (( SCALE < 3 || SCALE > 2147483647 || $# > 2 )); then
    echo "Usage: ./run.sh [scale factor >= 3] [--etl]" >&2
    exit 1
fi

ROOT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT_DIR"

if [[ ! -f .env && -z "${MSSQL_SA_PASSWORD:-}" ]]; then
    PASSWORD_SUFFIX=$(openssl rand -hex 24)
    printf 'MSSQL_SA_PASSWORD="Aa1!%s"\n' "$PASSWORD_SUFFIX" > .env
    chmod 600 .env
fi

mkdir -p data scripts sql benchmark_results

DATA_DIR="data/sf${SCALE}"
SCALE_ID=$(printf '%02d' "$SCALE")
DATABASE="tpcdi_${SCALE_ID}"

docker compose up -d sqlserver

echo "Waiting for SQL Server..."

SQL_READY=false

for ((i=1; i<=30; i++)); do
    if bash scripts/sqlcmd.sh -l 3 -Q "SELECT 1" \
        >/dev/null 2>&1; then
        SQL_READY=true
        break
    fi
    sleep 2
done

if [[ "$SQL_READY" = false ]]; then
    echo "ERROR: SQL Server initialization or authentication failed." >&2
    exit 1
fi

echo "SQL Server is ready."

dataset_complete() {
    local BATCH FILE

    for BATCH in Batch1 Batch2 Batch3; do
        for FILE in BatchDate.txt Trade.txt CashTransaction.txt DailyMarket.txt HoldingHistory.txt Prospect.csv WatchHistory.txt; do
            if [[ ! -s "$DATA_DIR/$BATCH/$FILE" ]]; then
                return 1
            fi
        done
    done

    for FILE in Date.txt Time.txt Industry.txt StatusType.txt TaxRate.txt TradeType.txt CustomerMgmt.xml HR.csv TradeHistory.txt; do
        if [[ ! -s "$DATA_DIR/Batch1/$FILE" ]]; then
            return 1
        fi
    done

    for BATCH in Batch2 Batch3; do
        for FILE in Account.txt Customer.txt; do
            if [[ ! -s "$DATA_DIR/$BATCH/$FILE" ]]; then
                return 1
            fi
        done
    done

    if ! compgen -G "$DATA_DIR/Batch1/FINWIRE????Q?" > /dev/null; then
        return 1
    fi

    return 0
}

if dataset_complete; then
    echo "Reusing existing dataset: $DATA_DIR"
else
    if [[ ! -f tools/digen/DIGen.jar ]]; then
        echo "ERROR: DIGen.jar not found in tools/digen/" >&2
        exit 1
    fi

    if [[ -d "$DATA_DIR" ]]; then
        BACKUP_DIR="${DATA_DIR}-incomplete-$(date +%Y%m%d-%H%M%S)-$$"
        echo "Incomplete dataset detected."
        echo "Moving incomplete dataset to $BACKUP_DIR"
        mv "$DATA_DIR" "$BACKUP_DIR"
    fi

    echo "Generating TPC-DI data for scale factor $SCALE..."

    docker compose run --rm generator bash -ec '
        mkdir -p /tmp/digen
        cp -a /tools/. /tmp/digen/
        cd /tmp/digen

        if [[ -d PDGF && ! -d pdgf ]]; then
            mv PDGF pdgf
        fi

        java -jar DIGen.jar -o "/data/sf$1" -sf "$1"
    ' _ "$SCALE"

    if ! dataset_complete; then
        echo "ERROR: Generated dataset is incomplete." >&2
        exit 1
    fi

    echo "Data generation completed successfully."
fi

echo "Creating database: $DATABASE"

bash scripts/sqlcmd.sh -d master -Q "IF DB_ID(N'$DATABASE') IS NULL CREATE DATABASE [$DATABASE]"

if [[ "$MODE" == "--etl" ]]; then
    exec bash scripts/run_etl.sh "$SCALE" "$DATA_DIR"
fi

echo "Creating warehouse schema..."

bash scripts/sqlcmd.sh -d "$DATABASE" -i /sql/schema/create_tables.sql

echo "Warehouse schema created successfully."

echo
echo "=================================================="
echo "TPC-DI environment initialized successfully."
echo "Scale factor: $SCALE"
echo "Dataset: $DATA_DIR"
echo "Database: $DATABASE"
echo "=================================================="