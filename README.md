# TPC-DI on SQL Server

This project implements the [TPC-DI 1.1.0](https://www.tpc.org/tpc_documents_current_versions/pdf/tpc-di_v1.1.0.pdf) data integration benchmark on SQL Server. DIGen produces a historical batch and two incremental batches per scale factor. Bash runs the pipeline; T-SQL handles staging and warehouse loads. Warehouse transformations are still under development.

## Run locally

You need Docker with Compose, Bash (WSL or Git Bash on Windows), and the DIGen toolkit in `tools/digen/`.

```bash
bash run.sh
```

This is the unified entrypoint: it starts SQL Server, generates or reuses `data/sf3/`,
and runs **1 warmup plus 5 measured benchmarks** on `tpcdi_03`. Pass another scale
factor to run a benchmark for that factor, for example `bash run.sh 6`. **Batch 1
rebuilds the warehouse**; later batches replace staging without resetting the warehouse.
Timing and row counts go to `benchmark_results/`.

To override the default with several scale factors:

```bash
bash run.sh 3 6 12 24
```

After setup, `run.sh` executes 1 warmup plus 5 measured runs for each scale factor,
stores raw reports in `benchmark_results/runs/sf{scale}/`, and generates averaged
plots and increment tables under `benchmark_results/`.

To rerun one batch using an existing dataset and database:

```bash
bash scripts/run_etl.sh 3 data/sf3 2
```

Run earlier batches before testing incrementals. SQL Server is available at `localhost,1434` with `sa` and the password from `.env` (or `MSSQL_SA_PASSWORD`). Stop it with `docker compose down`.

The tool writes:

- `benchmark_results/plots/scale_factor_trends.png`
- `benchmark_results/plots/historical/{fact,dim,ref}.png` (Batch 1 averages)
- `benchmark_results/plots/incremental/{fact,dim,ref}.png` (stacked Batch 2 + 3 averages)
- `benchmark_results/plots/total/{fact,dim,ref}.png` (stacked Batch 1 + 2 + 3 averages)
  Each scale factor uses a base color; later batches are lighter shades. Pass
  `--tables A B ...` to also write `selected.png` in each view directory.
- `benchmark_results/plots/increment_table.csv`
- `benchmark_results/plots/increment_table.md`
- `benchmark_results/plots/tpcdi_metrics.csv`, `tpcdi_metrics.md` and
  `tpcdi_throughput.png`
- one averaged CSV under `benchmark_results/averages/`

Audit and DImessages are omitted from table charts and increment rows, but their work remains part of batch elapsed time.
The timing CSV's `validation` column is `validated` if all applicable implemented
checks passed, `non_validated` if one or more failed (including missing or
duplicate expectations), and `not_checked` if there is no validation evidence. An audit mismatch does not stop ETL or exclude a timing.

To check validation without touching saved results or plots, run one full ETL in a throwaway database:

```bash
bash scripts/validate_audit.sh [SCALE] [--keep-db]   # default SCALE=3
```

It prints totals, non-validated tables and every audit check, writes
`benchmark_results/tpcdi_validation_sf{SCALE}_{PID}{,.audit}.csv`, and drops the database unless `--keep-db` is given. Exit status is 0 if all checks pass, 1 if any fail, and 2 on usage or ETL errors.

The TPC-DI metrics use R = staged input records (`staging` row count) and
E = batch elapsed seconds: `T_H = R_H / E_H`, `T_Ij = R_Ij / max(E_Ij, 1800)`,
and `TPC-DI_RPS = floor(sqrt(T_H * min(T_I1, T_I2)))`. The non-official
`T_I*_raw = R / E` columns are also reported because small scale factors finish
the incremental batches far below the 1800-second floor.

Every metric is compared with the smallest requested scale factor. 

## Work on a table

- Edit your table's files in [sql/historical/](sql/historical/) for Batch 1 and [sql/incremental/](sql/incremental/) for both Batches 2 and 3. The runner executes tables in dependency order.
- To load staging data without running transformations, use `bash scripts/load_staging.sh 3 data/sf3 [1|2|3]`. It replaces only the staging tables with the selected batch; the next benchmark run still performs its usual reset.
- Find the target columns in [sql/schema/](sql/schema/) and the input columns in [sql/staging/](sql/staging/). Incremental steps work from the current batch's staging plus existing warehouse data.
- Read `SESSION_CONTEXT(N'BatchID')` or `SESSION_CONTEXT(N'BatchDate')` for batch metadata. Report rows written once with `dbo.sp_ReportRowCount` and use `dbo.sp_LogMessage` for alerts. The runner commits each batch; table scripts should not commit independently. Remove `-- ETL STUB` when the step is implemented.
