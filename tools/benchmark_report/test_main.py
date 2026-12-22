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
        benchmarks = root / "benchmark_results"
        benchmarks.mkdir()
        legacy = benchmarks / "sf6.csv"
        legacy.write_text("legacy\n", encoding="utf-8")

        assert main.discover_runs(runs, 6, benchmarks) == [run_file]
