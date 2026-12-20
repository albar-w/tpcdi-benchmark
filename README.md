# TPC-DI on SQL Server

This project implements the [TPC-DI 1.1.0](https://www.tpc.org/tpc_documents_current_versions/pdf/tpc-di_v1.1.0.pdf) data integration benchmark on SQL Server. DIGen produces a historical batch and two incremental batches per scale factor. Bash runs the pipeline; T-SQL handles staging and warehouse loads. Warehouse transformations are still under development.

## Run locally

You need Docker with Compose, Bash (WSL or Git Bash on Windows), and the DIGen toolkit in `tools/digen/`.

```bash
bash run.sh 3 --etl
```

This starts SQL Server, generates or reuses `data/sf3/`, and runs all three batches on `tpcdi_03`. Use scale factors **3, 5, 10, and 20** for comparison. **Batch 1 rebuilds the warehouse**; later batches replace staging without resetting the warehouse. Timing and row counts go to `benchmark_results/`. Runs marked `stub` are not benchmark results.

To rerun one batch using an existing dataset and database:

```bash
bash scripts/run_etl.sh 3 data/sf3 2
```

Run earlier batches before testing incrementals. SQL Server is available at `localhost,1434` with `sa` and the password from `.env` (or `MSSQL_SA_PASSWORD`). Stop it with `docker compose down`.

## Work on a table

- Edit your table's files in [sql/historical/](sql/historical/) for Batch 1 and [sql/incremental/](sql/incremental/) for both Batches 2 and 3. The runner executes tables in dependency order.
- To load staging data without running transformations, use `bash scripts/load_staging.sh 3 data/sf3 [1|2|3]`. It replaces only the staging tables with the selected batch; the next benchmark run still performs its usual reset.
- Find the target columns in [sql/schema/](sql/schema/) and the input columns in [sql/staging/](sql/staging/). Incremental steps work from the current batch's staging plus existing warehouse data.
- Read `SESSION_CONTEXT(N'BatchID')` or `SESSION_CONTEXT(N'BatchDate')` for batch metadata. Report rows written once with `dbo.sp_ReportRowCount` and use `dbo.sp_LogMessage` for alerts. The runner commits each batch; table scripts should not commit independently. Remove `-- ETL STUB` when the step is implemented.
