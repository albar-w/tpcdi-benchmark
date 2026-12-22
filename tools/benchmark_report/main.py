import argparse
import csv
import sys
from collections import defaultdict
from pathlib import Path
from typing import Iterable

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


HEADERS = [
    "scale_factor",
    "batch_id",
    "phase",
    "table_name",
    "elapsed_ms",
    "row_count",
    "status",
]


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames is None:
            return []
        return [row for row in reader if row.get("status") != "stub"]


def discover_runs(runs_dir: Path, scale_factor: int, benchmarks_dir: Path) -> list[Path]:
    run_dir = runs_dir / f"sf{scale_factor}"
    if run_dir.is_dir():
        run_files = sorted(run_dir.glob("run-*.csv"))
        if run_files:
            return run_files
    legacy = benchmarks_dir / f"sf{scale_factor}.csv"
    return [legacy] if legacy.is_file() else []


def metric_label(row: dict[str, str]) -> str:
    batch = row.get("batch_id", "").strip()
    phase = row.get("phase", "").strip()
    table = row.get("table_name", "").strip()
    if phase == "table":
        return f"Batch {batch} table {table}"
    if batch:
        return f"Batch {batch} {phase}"
    return phase


def average_runs(paths: Iterable[Path]) -> dict[str, float]:
    result: dict[str, float] = {}
    for path in paths:
        rows = read_csv(path)
        within_run: dict[str, list[float]] = defaultdict(list)
        for row in rows:
            try:
                elapsed = float(row["elapsed_ms"])
            except (KeyError, TypeError, ValueError):
                continue
            if elapsed < 0:
                continue
            label = metric_label(row)
            within_run[label].append(elapsed)

        for label, values in within_run.items():
            result.setdefault(label, 0.0)
            result[label] += sum(values) / len(values)

    run_count = len(list(paths))
    if run_count:
        for label in result:
            result[label] /= run_count
    return result


def get_elapsed(rows: Iterable[dict[str, str]], phase: str, batch: str = "", table: str = "") -> float | None:
    for row in rows:
        if row.get("phase") == phase and row.get("batch_id", "").strip() == batch:
            if phase != "table" or row.get("table_name", "").strip() == table:
                try:
                    return float(row["elapsed_ms"])
                except (KeyError, TypeError, ValueError):
                    return None
    return None


def increment(elapsed: float | None, baseline: float | None) -> str:
    if elapsed is None or baseline is None or baseline <= 0:
        return "N/A"
    return f"{elapsed / baseline:.2f}x"


def write_averages(averages_dir: Path, scale_factor: int, paths: list[Path]) -> None:
    averages_dir.mkdir(parents=True, exist_ok=True)
    averages: dict[str, list[float]] = defaultdict(list)
    rows_by_label: dict[str, dict[str, str]] = {}
    for path in paths:
        for row in read_csv(path):
            try:
                elapsed = float(row["elapsed_ms"])
            except (KeyError, TypeError, ValueError):
                continue
            label = metric_label(row)
            averages[label].append(elapsed)
            rows_by_label[label] = row

    output = averages_dir / f"sf{scale_factor}.csv"
    with output.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=HEADERS)
        writer.writeheader()
        for label, values in averages.items():
            row = rows_by_label[label]
            writer.writerow({
                "scale_factor": scale_factor,
                "batch_id": row.get("batch_id", ""),
                "phase": row.get("phase", ""),
                "table_name": row.get("table_name", ""),
                "elapsed_ms": f"{sum(values) / len(values):.3f}",
                "row_count": row.get("row_count", ""),
                "status": "ok",
            })


def plot_trends(output: Path, scale_factors: list[int], averages: dict[int, dict[str, float]]) -> None:
    metrics = {
        "run": "Overall run",
        "batch1": "Batch 1",
        "batch2": "Batch 2",
        "batch3": "Batch 3",
    }

    fig, ax = plt.subplots(figsize=(10, 6))
    for metric, label in metrics.items():
        ys = []
        xs = []
        for sf in scale_factors:
            if metric == "run":
                value = averages[sf].get("run")
            else:
                value = averages[sf].get(f"Batch {metric[-1]} batch")
            if value is not None:
                xs.append(sf)
                ys.append(value / 1000)
        if ys:
            ax.plot(xs, ys, marker="o", linewidth=2, label=label)

    ax.set_xlabel("Scale factor")
    ax.set_ylabel("Average elapsed time (seconds)")
    ax.set_title("TPC-DI benchmark trend")
    ax.grid(True, alpha=0.25)
    ax.legend()
    fig.tight_layout()
    fig.savefig(output, dpi=160)
    plt.close(fig)


def plot_table_bars(
    output: Path,
    scale_factors: list[int],
    averages: dict[int, dict[str, float]],
    tables: list[str],
) -> None:
    if not tables:
        return
    labels = [f"Batch 1 table {table}" for table in tables]
    available = [
        label
        for label in labels
        if any(label in source for source in averages.values())
    ]
    if not available:
        return

    x = range(len(available))
    width = 0.8 / len(scale_factors)
    fig, ax = plt.subplots(figsize=(12, 7))
    for index, sf in enumerate(scale_factors):
        ys = [averages[sf].get(label, float("nan")) / 1000 for label in available]
        ax.bar(
            [position + (index - len(scale_factors) / 2) * width + width / 2 for position in x],
            ys,
            width=width,
            label=f"sf{sf}",
        )
    ax.set_xticks(list(x))
    ax.set_xticklabels(
        [label.replace("Batch 1 table ", "") for label in available],
        rotation=35,
        ha="right",
    )
    ax.set_ylabel("Average elapsed time (seconds)")
    ax.set_title("Batch 1 table ingestion comparison")
    ax.grid(True, axis="y", alpha=0.25)
    ax.legend()
    fig.tight_layout()
    fig.savefig(output, dpi=160)
    plt.close(fig)


def build_increment_table(
    scale_factors: list[int],
    averages: dict[int, dict[str, float]],
) -> list[dict[str, str]]:
    baseline_sf = min(scale_factors)
    all_labels: list[str] = []
    seen: set[str] = set()
    for sf in scale_factors:
        for label in averages[sf]:
            if label not in seen:
                seen.add(label)
                all_labels.append(label)

    preferred = [
        label
        for label in all_labels
        if label == "run"
        or label.startswith("Batch ")
        and " batch" in label
        or label.startswith("Batch 1 table ")
    ]
    rows: list[dict[str, str]] = []
    for label in preferred:
        baseline = averages[baseline_sf].get(label)
        row: dict[str, str] = {"metric": label}
        for sf in scale_factors:
            elapsed = averages[sf].get(label)
            row[f"sf{sf}_seconds"] = "" if elapsed is None else f"{elapsed / 1000:.3f}"
            row[f"sf{sf}_increment"] = increment(elapsed, baseline)
        rows.append(row)
    return rows


def write_increment_table(
    output_dir: Path,
    scale_factors: list[int],
    rows: list[dict[str, str]],
) -> None:
    csv_path = output_dir / "increment_table.csv"
    fieldnames = ["metric"]
    for sf in scale_factors:
        fieldnames.extend([f"sf{sf}_seconds", f"sf{sf}_increment"])
    with csv_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    markdown_path = output_dir / "increment_table.md"
    headers = ["Metric"] + [
        item
        for sf in scale_factors
        for item in (f"sf{sf} seconds", f"sf{sf} increment")
    ]
    with markdown_path.open("w", encoding="utf-8") as handle:
        handle.write("| " + " | ".join(headers) + " |\n")
        handle.write("| " + " | ".join(["---"] * len(headers)) + " |\n")
        for row in rows:
            values = [row["metric"]]
            for sf in scale_factors:
                values.extend([row[f"sf{sf}_seconds"], row[f"sf{sf}_increment"]])
            handle.write("| " + " | ".join(values) + " |\n")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Compare TPC-DI benchmark scale factors")
    parser.add_argument("--scale-factors", nargs="+", type=int, required=True)
    parser.add_argument("--benchmarks-dir", type=Path, default=Path("benchmark_results"))
    parser.add_argument("--runs-dir", type=Path, default=Path("benchmark_results/runs"))
    parser.add_argument("--output-dir", type=Path, default=Path("benchmark_results/plots"))
    parser.add_argument("--averages-dir", type=Path, default=Path("benchmark_results/averages"))
    parser.add_argument(
        "--tables",
        nargs="+",
        default=[
            "DimCompany",
            "DimCustomer",
            "DimAccount",
            "FactMarketHistory",
            "DimTrade",
            "FactCashBalances",
            "FactWatches",
            "FactHoldings",
        ],
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    scale_factors = sorted(set(args.scale_factors))
    args.output_dir.mkdir(parents=True, exist_ok=True)

    averages: dict[int, dict[str, float]] = {}
    for sf in scale_factors:
        paths = discover_runs(args.runs_dir, sf, args.benchmarks_dir)
        if not paths:
            print(f"ERROR: No benchmark CSV found for scale factor {sf}", file=sys.stderr)
            return 2
        write_averages(args.averages_dir, sf, paths)

        raw_averages: dict[str, float] = {}
        for path in paths:
            for row in read_csv(path):
                try:
                    elapsed = float(row["elapsed_ms"])
                except (KeyError, TypeError, ValueError):
                    continue
                label = metric_label(row)
                raw_averages.setdefault(label, 0.0)
                raw_averages[label] += elapsed

        count_by_label: dict[str, int] = defaultdict(int)
        for path in paths:
            seen_in_run: set[str] = set()
            for row in read_csv(path):
                label = metric_label(row)
                if label not in seen_in_run:
                    seen_in_run.add(label)
                    count_by_label[label] += 1

        for label, total in raw_averages.items():
            raw_averages[label] = total / max(count_by_label[label], 1)
        averages[sf] = raw_averages

    plot_trends(args.output_dir / "scale_factor_trends.png", scale_factors, averages)

    plot_table_bars(
        args.output_dir / "table_comparison.png",
        scale_factors,
        averages,
        args.tables,
    )

    rows = build_increment_table(scale_factors, averages)
    write_increment_table(args.output_dir, scale_factors, rows)

    print(csv_header := "metric," + ",".join(f"sf{sf}" for sf in scale_factors))
    for row in rows:
        print(
            row["metric"]
            + ","
            + ",".join(row[f"sf{sf}_increment"] for sf in scale_factors)
        )
    print(f"\nPlots: {args.output_dir / 'scale_factor_trends.png'}")
    print(f"Table chart: {args.output_dir / 'table_comparison.png'}")
    print(f"Increment table: {args.output_dir / 'increment_table.csv'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
