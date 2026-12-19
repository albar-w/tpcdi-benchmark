#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
set -e

SCALE=${1:-3}

if [[ ! "$SCALE" =~ ^[1-9][0-9]*$ ]] || (( SCALE < 3 )); then
    echo "Usage: ./run.sh [scale factor >= 3]" >&2
    exit 1
fi

ROOT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT_DIR"

if [[ ! -f .env && -z "${MSSQL_SA_PASSWORD:-}" ]]; then
    printf 'MSSQL_SA_PASSWORD="Aa1!%s"\n' "$(openssl rand -hex 24)" > .env
fi

mkdir -p data scripts sql benchmark_results

DATA_DIR="data/sf${SCALE}"
SCALE_ID=$(printf '%02d' "$SCALE")
DATABASE="tpcdi_${SCALE_ID}"

docker compose up -d sqlserver

echo "Waiting for SQL Server..."

SQL_READY=false

for ((i=1; i<=30; i++)); do
    if docker compose exec -T sqlserver bash -c \
        'SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -l 3 -Q "SELECT 1"' \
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

if [[ ! -d "$DATA_DIR" ]]; then
    echo "Generating TPC-DI data for scale factor $SCALE..."

    if [[ ! -f tools/digen/DIGen.jar ]]; then
        echo "ERROR: DIGen.jar not found in tools/digen/" >&2
        exit 1
    fi

    docker compose run --rm generator bash -c '
        mkdir -p /tmp/digen
        cp -a /tools/. /tmp/digen/
        cd /tmp/digen

        if [[ -d PDGF && ! -d pdgf ]]; then
            mv PDGF pdgf
        fi

        java -jar DIGen.jar -o "/data/sf$1" -sf "$1"
    ' _ "$SCALE"
else
    echo "Reusing existing dataset: $DATA_DIR"
fi

for BATCH in Batch1 Batch2 Batch3; do
    if [[ ! -f "$DATA_DIR/$BATCH/BatchDate.txt" ||
          ! -f "$DATA_DIR/$BATCH/Trade.txt" ]]; then
        echo "ERROR: Missing source files in $BATCH" >&2
        exit 1
    fi
done

echo "Creating database: $DATABASE"

docker compose exec -T sqlserver bash -c \
    'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b "$@"' \
    _ -d master -Q "IF DB_ID(N'$DATABASE') IS NULL CREATE DATABASE [$DATABASE]"

echo "TPC-DI environment initialized successfully."
echo "Scale factor: $SCALE"
echo "Dataset: $DATA_DIR"
echo "Database: $DATABASE"

echo "Creating warehouse schema..."

docker compose exec -T sqlserver bash -c \
    'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b "$@"' \
    _ -d "$DATABASE" -i /sql/schema/create_tables.sql

echo "Warehouse schema created successfully."