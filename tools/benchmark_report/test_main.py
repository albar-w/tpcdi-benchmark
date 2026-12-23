import csv
import tempfile
from pathlib import Path

import main


def write_report(path: Path, elapsed_values: list[float]) -> None:
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=main.HEADERS)
        writer.writeheader()
        for elapsed in elapsed_values:
            writer.writerow({
                "scale_factor": "3",
                "batch_id": "1",
                "phase": "table",
                "table_name": "DimCompany",
                "elapsed_ms": f"{elapsed:.3f}",
                "row_count": "100",
                "status": "ok",
            })


def test_average_across_five_runs() -> None:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        paths = []
        for run in range(5):
            path = root / f"run-{run + 1}.csv"
            write_report(path, [100 + run])
            paths.append(path)

        averages = main.average_runs(paths)
        assert averages["Batch 1 table DimCompany"] == 102


def test_increment_uses_smallest_scale_as_baseline() -> None:
    averages = {
        3: {"Batch 1 table DimCompany": 5000},
        6: {"Batch 1 table DimCompany": 15000},
    }
    elapsed = averages[6]["Batch 1 table DimCompany"]
    baseline = averages[3]["Batch 1 table DimCompany"]
    assert main.increment(elapsed, baseline) == "3.00x"
    assert main.increment(baseline, baseline) == "1.00x"


def test_missing_and_zero_values_are_not_divided() -> None:
    assert main.increment(None, 5000) == "N/A"
    assert main.increment(5000, None) == "N/A"
    assert main.increment(5000, 0) == "N/A"


def test_discovery_prefers_repeated_runs() -> None:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        runs = root / "runs"
        run_dir = runs / "sf6"
        run_dir.mkdir(parents=True)
        run_file = run_dir / "run-1.csv"
        run_file.write_text("scale_factor\n", encoding="utf-8")
        (run_dir / "run-1.audit.csv").write_text("batch_id\n", encoding="utf-8")
        benchmarks = root / "benchmark_results"
        benchmarks.mkdir()
        legacy = benchmarks / "sf6.csv"
        legacy.write_text("legacy\n", encoding="utf-8")

        assert main.discover_runs(runs, 6, benchmarks) == [run_file]


def test_validation_failure_keeps_timing_in_average(tmp_path: Path) -> None:
    paths = []
    for index, validation in enumerate(("validated", "non_validated", "")):
        path = tmp_path / f"run-{index}.csv"
        path.write_text(
            "scale_factor,batch_id,phase,table_name,elapsed_ms,row_count,status,validation\n"
            f"3,,run,,{100 + index * 10},,ok,{validation}\n",
            encoding="utf-8",
        )
        paths.append(path)

    assert main.write_averages(tmp_path, 3, paths[:1]) == "validated"
    assert main.write_averages(tmp_path, 3, paths[::2]) == "not_checked"
    assert main.write_averages(tmp_path, 3, paths) == "non_validated"
    row, = main.read_csv(tmp_path / "sf3.csv")
    assert row["validation"] == "non_validated"
    assert float(row["elapsed_ms"]) == 110


def tpcdi_inputs(e1: float, e2: float, e3: float) -> tuple[dict[str, float], dict[str, float]]:
    elapsed = {"Batch 1 batch": e1 * 1000, "Batch 2 batch": e2 * 1000, "Batch 3 batch": e3 * 1000}
    rows = {"Batch 1 staging": 1_000_000, "Batch 2 staging": 36_000, "Batch 3 staging": 72_000}
    return elapsed, rows


def test_tpcdi_historical_and_incremental_floor() -> None:
    metrics = main.tpcdi_metrics(*tpcdi_inputs(100, 10, 3600))
    assert metrics["T_H"] == 10_000
    assert metrics["T_I1"] == 36_000 / 1800
    assert metrics["T_I1_raw"] == 3_600
    assert metrics["T_I2"] == 72_000 / 3600


def test_tpcdi_global_uses_min_and_floors() -> None:
    metrics = main.tpcdi_metrics(*tpcdi_inputs(100, 10, 10))
    # T_H = 10000, T_I1 = 20, T_I2 = 40 -> floor(sqrt(10000 * 20)) = 447
    assert metrics["TPC-DI_RPS"] == 447


def test_tpcdi_missing_inputs_are_none() -> None:
    elapsed, rows = tpcdi_inputs(100, 10, 10)
    del rows["Batch 3 staging"]
    metrics = main.tpcdi_metrics(elapsed, rows)
    assert metrics["T_I2"] is None
    assert metrics["TPC-DI_RPS"] is None
    assert metrics["T_H"] == 10_000


def test_table_categories() -> None:
    categories = main.categorise_tables(["FactHoldings", "DimCompany", "DImessages", "Audit"])
    assert categories == {
        "fact": ["FactHoldings"],
        "dim": ["DimCompany"],
        "ref": ["DImessages", "Audit"],
    }


def test_table_elapsed_aggregates_only_requested_batches() -> None:
    averages = {
        3: {
            "Batch 1 table FactMarketHistory": 500_000,
            "Batch 2 table FactMarketHistory": 20_000,
            "Batch 3 table FactMarketHistory": 30_000,
        }
    }
    assert main.table_elapsed_ms(averages, 3, "FactMarketHistory", (1,)) == 500_000
    assert main.table_elapsed_ms(averages, 3, "FactMarketHistory", (2, 3)) == 50_000
    assert main.table_elapsed_ms(averages, 3, "FactMarketHistory", (1, 2, 3)) == 550_000


def test_benchmark_tables_include_all_batches() -> None:
    averages = {
        3: {
            "Batch 1 table DimCompany": 10,
            "Batch 2 table FactHoldings": 20,
            "Batch 3 table Audit": 30,
        }
    }
    assert main.benchmark_tables([3], averages) == ["DimCompany", "FactHoldings", "Audit"]


def test_diagnostic_tables_are_excluded_from_comparisons(tmp_path: Path) -> None:
    averages = {3: {"Batch 1 table Audit": 20, "Batch 1 table DImessages": 30, "Batch 1 table DimDate": 40}}
    rows = main.build_increment_table([3], averages)
    assert [row["metric"] for row in rows] == ["Batch 1 table DimDate"]
    assert not main.plot_table_bars(tmp_path / "selected.png", [3], averages, ["Audit", "DImessages"], "Selected")


def test_size_increment_table_uses_rows_relative_to_smallest_scale() -> None:
    row_counts = {
        3: {
            "Batch 1 staging table stg_Trade": 100,
            "Batch 1 table DimCustomer": 20,
        },
        6: {
            "Batch 1 staging table stg_Trade": 250,
            "Batch 1 table DimCustomer": 44,
        },
    }

    input_rows = main.build_size_increment_table(
        [3, 6],
        row_counts,
        lambda label: " staging table " in label,
    )
    output_rows = main.build_size_increment_table(
        [3, 6],
        row_counts,
        lambda label: " table " in label and " staging table " not in label,
    )

    assert input_rows[0]["sf3_rows"] == "100"
    assert input_rows[0]["sf6_rows"] == "250"
    assert input_rows[0]["sf6_increment"] == "2.50x"
    assert output_rows[0]["sf6_rows"] == "44"
    assert output_rows[0]["sf6_increment"] == "2.20x"


def test_read_staging_row_counts(tmp_path: Path) -> None:
    counts_path = tmp_path / "sf6_batch1.csv"
    counts_path.write_text(
        "batch_id,table_name,row_count\n"
        "1,stg_Prospect,29964\n"
        "1,stg_DailyMarket,1000\n",
        encoding="utf-8",
    )

    counts = main.read_staging_row_counts(tmp_path, 6)

    assert counts["Batch 1 staging table stg_Prospect"] == 29964
    assert counts["Batch 1 staging table stg_DailyMarket"] == 1000
