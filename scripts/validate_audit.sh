#!/usr/bin/env bash
# Run one full ETL (batches 1-3) in a throwaway database and report audit checks.
# Does not touch benchmark_results/sf{scale}.csv, saved runs, averages or plots.
# Exit status: 0 if every check passed, 1 if any check failed, 2 on usage/ETL error.
set -euo pipefail

usage() {
    echo "Usage: bash scripts/validate_audit.sh [SCALE] [--keep-db]" >&2
    exit 2
}

scale=3
keep_db=0
for arg in "$@"; do
    case "$arg" in
        --keep-db) keep_db=1 ;;
        -h|--help) usage ;;
        *) [[ "$arg" =~ ^[1-9][0-9]*$ ]] || usage; scale=$arg ;;
    esac
done

cd -- "$(dirname -- "$0")/.."
data_dir="data/sf${scale}"
[[ -d "$data_dir/Batch1" && -d "$data_dir/Batch2" && -d "$data_dir/Batch3" ]] || {
    echo "ERROR: $data_dir is missing; generate it first (bash run.sh $scale)." >&2
    exit 2
}

db="tpcdi_validation_sf${scale}_$$"
report="benchmark_results/$db.csv"
audit="benchmark_results/$db.audit.csv"

cleanup() {
    if (( keep_db )); then
        echo "Kept database: $db"
    else
        bash scripts/sqlcmd.sh -d master -Q "DROP DATABASE IF EXISTS [$db]" >/dev/null || true
    fi
}
trap cleanup EXIT

bash scripts/sqlcmd.sh -d master -Q "CREATE DATABASE [$db]" >/dev/null
bash scripts/run_etl.sh "$scale" "$data_dir" all "$db" || exit 2

echo
echo "== Timing rows (totals and non-validated tables) =="
awk -F, 'NR == 1 || $3 == "run" || $3 == "batch" || $8 == "non_validated"' "$report" | column -t -s,

echo
echo "== Audit checks =="
column -t -s, "$audit"

echo
awk -F, 'NR > 1 { total++; if ($6 != "pass") failed++ }
    END { printf "Audit: %d/%d checks passed\n", total - failed, total }' "$audit"
echo "Reports: $report, $audit"

if awk -F, 'NR > 1 && $6 != "pass" { bad = 1 } END { exit !bad }' "$audit"; then
    exit 1
fi
