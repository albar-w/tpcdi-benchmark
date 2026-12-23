import argparse
import csv
import math
import sys
from collections import defaultdict
from pathlib import Path
from typing import Iterable

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch


HEADERS = [
    "scale_factor",
    "batch_id",
    "phase",
    "table_name",
    "elapsed_ms",
    "row_count",
    "status",
    "validation",
]
DIAGNOSTIC_TABLES = {"audit", "dimessages"}


def read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames is None:
            return []
        return [row for row in reader if row.get("status") != "stub"]


def discover_runs(runs_dir: Path, scale_factor: int, benchmarks_dir: Path) -> list[Path]:
    run_dir = runs_dir / f"sf{scale_factor}"
    if run_dir.is_dir():
        run_files = sorted(path for path in run_dir.glob("run-*.csv") if path.stem[4:].isdigit())
        if run_files:
            return run_files
    legacy = benchmarks_dir / f"sf{scale_factor}.csv"
    return [legacy] if legacy.is_file() else []


def metric_label(row: dict[str, str]) -> str:
    batch = row.get("batch_id", "").strip()
    phase = row.get("phase", "").strip()
    table = row.get("table_name", "").strip()
    if phase == "staging_table":
        return f"Batch {batch} staging table {table}"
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


def combined_validation(values: list[str], run_count: int) -> str:
    if "non_validated" in values:
        return "non_validated"
    if run_count and len(values) == run_count and all(value == "validated" for value in values):
        return "validated"
    return "not_checked"


def write_averages(averages_dir: Path, scale_factor: int, paths: list[Path]) -> str:
    averages_dir.mkdir(parents=True, exist_ok=True)
    averages: dict[str, list[float]] = defaultdict(list)
    rows_by_label: dict[str, dict[str, str]] = {}
    validations: dict[str, list[str]] = defaultdict(list)
    for path in paths:
        run_validations: dict[str, list[str]] = defaultdict(list)
        for row in read_csv(path):
            try:
                elapsed = float(row["elapsed_ms"])
            except (KeyError, TypeError, ValueError):
                continue
            label = metric_label(row)
            averages[label].append(elapsed)
            rows_by_label[label] = row
            run_validations[label].append(row.get("validation", "not_checked"))
        for label, values in run_validations.items():
            validations[label].append(combined_validation(values, len(values)))

    validation_by_label = {label: combined_validation(values, len(paths)) for label, values in validations.items()}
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
                "validation": validation_by_label[label],
            })
    return validation_by_label.get("run", "not_checked")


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


TABLE_PREFIX = "Batch 1 table "
INCREMENTAL_MIN_SECONDS = 1800.0
PLOT_VIEWS = {
    "historical": ((1,), "Historical load (Batch 1)"),
    "incremental": ((2, 3), "Incremental loads (Batches 2 + 3)"),
    "total": ((1, 2, 3), "Total (Batches 1 + 2 + 3)"),
}
CATEGORY_TITLES = {"fact": "Fact tables", "dim": "Dimension tables", "ref": "Reference tables"}
LEGACY_TABLE_PLOTS = (
    "tables_fact.png",
    "tables_dim.png",
    "tables_ref.png",
    "tables_other.png",
    "tables_selected.png",
)


def categorise_tables(tables: Iterable[str]) -> dict[str, list[str]]:
    categories: dict[str, list[str]] = {"fact": [], "dim": [], "ref": []}
    for table in tables:
        if table.startswith("Fact"):
            categories["fact"].append(table)
        elif table.startswith("Dim"):
            categories["dim"].append(table)
        else:
            categories["ref"].append(table)
    return categories


def benchmark_tables(scale_factors: list[int], averages: dict[int, dict[str, float]]) -> list[str]:
    tables: list[str] = []
    for sf in scale_factors:
        for label in averages[sf]:
            prefix, separator, table = label.partition(" table ")
            if separator and prefix.startswith("Batch ") and prefix[6:].isdigit() and table not in tables:
                tables.append(table)
    return tables


def table_label(batch: int, table: str) -> str:
    return f"Batch {batch} table {table}"


def table_elapsed_ms(
    averages: dict[int, dict[str, float]],
    scale_factor: int,
    table: str,
    batches: tuple[int, ...],
) -> float | None:
    values = [
        averages[scale_factor][table_label(batch, table)]
        for batch in batches
        if table_label(batch, table) in averages[scale_factor]
    ]
    return sum(values) if values else None


def lighten(color: tuple[float, ...], amount: float) -> tuple[float, float, float]:
    """Blend an RGB colour towards white; amount 0 keeps it, 1 gives white."""
    return tuple(channel + (1 - channel) * amount for channel in color[:3])


def plot_table_bars(
    output: Path,
    scale_factors: list[int],
    averages: dict[int, dict[str, float]],
    tables: list[str],
    title: str,
    batches: tuple[int, ...] = (1,),
) -> bool:
    available = [
        table
        for table in tables
        if table.casefold() not in DIAGNOSTIC_TABLES
        and any(
            table_elapsed_ms(averages, sf, table, batches) is not None
            for sf in scale_factors
        )
    ]
    if not available:
        return False

    output.parent.mkdir(parents=True, exist_ok=True)
    x = range(len(available))
    width = 0.8 / len(scale_factors)
    colors = plt.get_cmap("tab10").colors
    shades = (0.0, 0.4, 0.65)
    fig, ax = plt.subplots(figsize=(max(8, len(available) * 0.9 + 3), 7))
    for index, sf in enumerate(scale_factors):
        positions = [
            position + (index - len(scale_factors) / 2) * width + width / 2
            for position in x
        ]
        base_color = colors[index % len(colors)]
        bottoms = [0.0] * len(available)
        for batch_index, batch in enumerate(batches):
            elapsed = [
                averages[sf].get(table_label(batch, table), 0.0) / 1000
                for table in available
            ]
            if len(batches) == 1:
                elapsed = [
                    float("nan")
                    if table_label(batch, table) not in averages[sf]
                    else averages[sf][table_label(batch, table)] / 1000
                    for table in available
                ]
            ax.bar(
                positions,
                elapsed,
                width=width,
                bottom=bottoms if len(batches) > 1 else None,
                color=lighten(base_color, shades[batch_index]),
                edgecolor="white" if len(batches) > 1 else None,
                linewidth=0.4,
                label=f"sf{sf}" if len(batches) == 1 else "_nolegend_",
            )
            if len(batches) > 1:
                bottoms = [bottom + segment for bottom, segment in zip(bottoms, elapsed)]
    ax.set_xticks(list(x))
    ax.set_xticklabels(available, rotation=35, ha="right")
    ax.set_ylabel(
        "Sum of average elapsed times (seconds)"
        if len(batches) > 1
        else "Average elapsed time (seconds)"
    )
    ax.set_title(title)
    ax.grid(True, axis="y", alpha=0.25)
    if len(batches) == 1:
        ax.legend()
        fig.tight_layout()
    else:
        totals_by_table = [
            max(
                sum(
                    averages[sf].get(table_label(batch, table), 0.0)
                    for batch in batches
                )
                for sf in scale_factors
            )
            for table in available
        ]
        tallest_index = totals_by_table.index(max(totals_by_table))
        legend_loc = "upper left" if tallest_index >= len(available) / 2 else "upper right"
        legend_x = 0.0 if legend_loc == "upper left" else 1.0

        scale_handles = [
            Patch(facecolor=colors[index % len(colors)], label=f"sf{sf}")
            for index, sf in enumerate(scale_factors)
        ]
        scale_legend = ax.legend(
            handles=scale_handles,
            title="Scale factor",
            loc=legend_loc,
            bbox_to_anchor=(legend_x, 1.0),
            ncol=2,
            fontsize="small",
        )
        ax.add_artist(scale_legend)
        batch_handles = [
            Patch(
                facecolor=lighten((0.25, 0.25, 0.25), shades[index]),
                label=f"Batch {batch}",
            )
            for index, batch in enumerate(batches)
        ]
        ax.legend(
            handles=batch_handles,
            title="Batch",
            loc=legend_loc,
            bbox_to_anchor=(legend_x, 0.88),
            fontsize="small",
        )
        fig.tight_layout()
    fig.savefig(output, dpi=160)
    plt.close(fig)
    return True


def average_row_counts(paths: list[Path]) -> dict[str, float]:
    values: dict[str, list[float]] = defaultdict(list)
    for path in paths:
        for row in read_csv(path):
            try:
                count = float(row["row_count"])
            except (KeyError, TypeError, ValueError):
                continue
            values[metric_label(row)].append(count)
    return {label: sum(items) / len(items) for label, items in values.items()}


def read_staging_row_counts(counts_dir: Path, scale_factor: int) -> dict[str, float]:
    values: dict[str, float] = {}
    for path in sorted(counts_dir.glob(f"sf{scale_factor}_batch*.csv")):
        for row in read_csv(path):
            try:
                batch = int(row["batch_id"])
                table = row["table_name"].strip()
                count = float(row["row_count"])
            except (KeyError, TypeError, ValueError):
                continue
            values[f"Batch {batch} staging table {table}"] = count
    return values


def tpcdi_metrics(elapsed: dict[str, float], row_counts: dict[str, float]) -> dict[str, float | None]:
    """TPC-DI throughput: R = staged input records, E = batch elapsed seconds."""
    metrics: dict[str, float | None] = {}
    for batch, key in ((1, "H"), (2, "I1"), (3, "I2")):
        records = row_counts.get(f"Batch {batch} staging")
        elapsed_ms = elapsed.get(f"Batch {batch} batch")
        seconds = None if elapsed_ms is None else elapsed_ms / 1000
        metrics[f"R_{key}"] = records
        metrics[f"E_{key}"] = seconds
        valid = records is not None and seconds is not None and seconds > 0
        if key == "H":
            metrics["T_H"] = records / seconds if valid else None
        else:
            metrics[f"T_{key}"] = records / max(seconds, INCREMENTAL_MIN_SECONDS) if valid else None
            metrics[f"T_{key}_raw"] = records / seconds if valid else None

    t_h, t_i1, t_i2, t_i1_raw, t_i2_raw = \
        metrics["T_H"], metrics["T_I1"], metrics["T_I2"], metrics["T_I1_raw"], metrics["T_I2_raw"]
    if t_h is None or t_i1 is None or t_i2 is None:
        metrics["TPC-DI_RPS"] = None
    else:
        metrics["TPC-DI_RPS"] = float(math.floor(math.sqrt(t_h * min(t_i1, t_i2))))
        metrics["TPC-DI_RPS_raw"] = float(math.floor(math.sqrt(t_h * min(t_i1_raw, t_i2_raw))))
    return metrics


TPCDI_COLUMNS = [
    "R_H", "E_H", "T_H",
    "R_I1", "E_I1", "T_I1", "T_I1_raw",
    "R_I2", "E_I2", "T_I2", "T_I2_raw",
    "TPC-DI_RPS", "TPC-DI_RPS_raw"
]


def format_metric(value: float | None) -> str:
    if value is None:
        return "N/A"
    if value == int(value):
        return str(int(value))
    return f"{value:.2f}"


def build_tpcdi_table(
    scale_factors: list[int],
    metrics: dict[int, dict[str, float | None]],
    validations: dict[int, str],
) -> list[dict[str, str]]:
    baseline = metrics[min(scale_factors)]
    rows = []
    for sf in scale_factors:
        row = {"scale_factor": str(sf)}
        row.update({column: format_metric(metrics[sf][column]) for column in TPCDI_COLUMNS})
        row["T_H_increment"] = increment(metrics[sf]["T_H"], baseline["T_H"])
        row["TPC-DI_RPS_increment"] = increment(metrics[sf]["TPC-DI_RPS"], baseline["TPC-DI_RPS"])
        row["TPC-DI_RPS_raw_increment"] = increment(metrics[sf]["TPC-DI_RPS_raw"], baseline["TPC-DI_RPS_raw"])
        row["validation"] = validations[sf]
        rows.append(row)
    return rows


def write_tpcdi_table(output_dir: Path, rows: list[dict[str, str]]) -> None:
    fieldnames = ["scale_factor", *TPCDI_COLUMNS, "T_H_increment", "TPC-DI_RPS_increment", "TPC-DI_RPS_raw_increment", 
                  "validation"]
    with (output_dir / "tpcdi_metrics.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    with (output_dir / "tpcdi_metrics.md").open("w", encoding="utf-8") as handle:
        handle.write(
            "R = staged input records, E = batch elapsed seconds, T = rows/s. "
            f"T_I uses max(E, {INCREMENTAL_MIN_SECONDS:.0f}); T_I*_raw = R/E (non-official). "
            "Validation covers only implemented audit checks and does not filter timings.\n\n"
        )
        handle.write("| " + " | ".join(fieldnames) + " |\n")
        handle.write("| " + " | ".join(["---"] * len(fieldnames)) + " |\n")
        for row in rows:
            handle.write("| " + " | ".join(row[name] for name in fieldnames) + " |\n")


def plot_tpcdi(
    output: Path,
    scale_factors: list[int],
    metrics: dict[int, dict[str, float | None]],
    use_raw = False
) -> None:
    series = {
        "T_H": "Historical T_H",
        "T_I1" if not use_raw else "T_I1_raw": "Incremental T_I1",
        "T_I2" if not use_raw else "T_I2_raw": "Incremental T_I2",
        "TPC-DI_RPS" if not use_raw else "TPC-DI_RPS_raw": "TPC-DI_RPS",
    }
    x = range(len(scale_factors))
    width = 0.8 / len(series)
    fig, ax = plt.subplots(figsize=(10, 6))
    maxys = 0
    for index, (key, label) in enumerate(series.items()):
        ys = [metrics[sf][key] or float("nan") for sf in scale_factors]
        ax.bar(
            [position + (index - len(series) / 2) * width + width / 2 for position in x],
            ys,
            width=width,
            label=label,
        )
        if max(ys) > maxys:
            maxys = max(ys)
    ax.set_xticks(list(x))
    ax.set_xticklabels([f"sf{sf}" for sf in scale_factors])
    ax.set_yscale("log")
    ax.set_yticks([10**e for e in range(1, 10) if 10**(e-1) < maxys])
    ax.set_ylabel("Rows per second (log scale)")
    ax.set_title("TPC-DI throughput")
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
        or (label.startswith(TABLE_PREFIX) and label[len(TABLE_PREFIX):].casefold() not in DIAGNOSTIC_TABLES)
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
    csv_path = output_dir / "etl_time_increment_table.csv"
    legacy_csv = output_dir / "increment_table.csv"
    legacy_csv.unlink(missing_ok=True)
    (output_dir / "increment_table.md").unlink(missing_ok=True)
    fieldnames = ["metric"]
    for sf in scale_factors:
        fieldnames.extend([f"sf{sf}_seconds", f"sf{sf}_increment"])
    with csv_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def build_size_increment_table(
    scale_factors: list[int],
    row_counts: dict[int, dict[str, float]],
    label_filter,
) -> list[dict[str, str]]:
    baseline_sf = min(scale_factors)
    all_labels: list[str] = []
    seen: set[str] = set()
    for sf in scale_factors:
        for label in row_counts[sf]:
            if label_filter(label) and label not in seen:
                seen.add(label)
                all_labels.append(label)

    rows: list[dict[str, str]] = []
    for label in all_labels:
        baseline = row_counts[baseline_sf].get(label)
        row: dict[str, str] = {"metric": label}
        for sf in scale_factors:
            count = row_counts[sf].get(label)
            row[f"sf{sf}_rows"] = "" if count is None else str(int(count))
            row[f"sf{sf}_increment"] = increment(count, baseline)
        rows.append(row)
    return rows


def write_size_increment_table(
    output_dir: Path,
    filename: str,
    scale_factors: list[int],
    rows: list[dict[str, str]],
) -> None:
    fieldnames = ["metric"]
    for sf in scale_factors:
        fieldnames.extend([f"sf{sf}_rows", f"sf{sf}_increment"])
    with (output_dir / filename).open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Compare TPC-DI benchmark scale factors")
    parser.add_argument("--scale-factors", nargs="+", type=int, required=True)
    parser.add_argument("--benchmarks-dir", type=Path, default=Path("benchmark_results"))
    parser.add_argument("--runs-dir", type=Path, default=Path("benchmark_results/runs"))
    parser.add_argument("--output-dir", type=Path, default=Path("benchmark_results/plots"))
    parser.add_argument("--averages-dir", type=Path, default=Path("benchmark_results/averages"))
    parser.add_argument(
        "--staging-counts-dir",
        type=Path,
        default=Path("benchmark_results/staging"),
    )
    parser.add_argument(
        "--tables",
        nargs="+",
        default=None,
        help="Optional table subset, written to historical/selected.png, incremental/selected.png and total/selected.png",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    scale_factors = sorted(set(args.scale_factors))
    args.output_dir.mkdir(parents=True, exist_ok=True)

    averages: dict[int, dict[str, float]] = {}
    metrics: dict[int, dict[str, float | None]] = {}
    row_counts_by_sf: dict[int, dict[str, float]] = {}
    validations: dict[int, str] = {}
    for sf in scale_factors:
        paths = discover_runs(args.runs_dir, sf, args.benchmarks_dir)
        if not paths:
            print(f"ERROR: No benchmark CSV found for scale factor {sf}", file=sys.stderr)
            return 2
        validations[sf] = write_averages(args.averages_dir, sf, paths)
        averages[sf] = average_runs(paths)
        row_counts_by_sf[sf] = average_row_counts(paths)
        row_counts_by_sf[sf].update(read_staging_row_counts(args.staging_counts_dir, sf))
        metrics[sf] = tpcdi_metrics(averages[sf], row_counts_by_sf[sf])

    outputs = [args.output_dir / "scale_factor_trends.png"]
    plot_trends(outputs[0], scale_factors, averages)

    for legacy_plot in LEGACY_TABLE_PLOTS:
        (args.output_dir / legacy_plot).unlink(missing_ok=True)
    for view in PLOT_VIEWS:
        (args.output_dir / view / "selected.png").unlink(missing_ok=True)

    categories = categorise_tables(benchmark_tables(scale_factors, averages))
    if args.tables:
        categories["selected"] = args.tables
    for view, (batches, view_title) in PLOT_VIEWS.items():
        for name, tables in categories.items():
            path = args.output_dir / view / f"{name}.png"
            title = f"{view_title}: {CATEGORY_TITLES.get(name, 'Selected tables')}"
            if plot_table_bars(path, scale_factors, averages, tables, title, batches):
                outputs.append(path)

    rows = build_increment_table(scale_factors, averages)
    write_increment_table(args.output_dir, scale_factors, rows)

    input_rows = build_size_increment_table(
        scale_factors,
        row_counts_by_sf,
        lambda label: " staging table " in label,
    )
    write_size_increment_table(
        args.output_dir,
        "input_size_increment_table.csv",
        scale_factors,
        input_rows,
    )

    output_rows = build_size_increment_table(
        scale_factors,
        row_counts_by_sf,
        lambda label: (
            " table " in label
            and " staging table " not in label
            and label.split(" table ", 1)[1].casefold() not in DIAGNOSTIC_TABLES
        ),
    )
    write_size_increment_table(
        args.output_dir,
        "output_size_increment_table.csv",
        scale_factors,
        output_rows,
    )

    tpcdi_rows = build_tpcdi_table(scale_factors, metrics, validations)
    write_tpcdi_table(args.output_dir, tpcdi_rows)
    tpcdi_plot = args.output_dir / "tpcdi_throughput.png"
    plot_tpcdi(tpcdi_plot, scale_factors, metrics)
    outputs.append(tpcdi_plot)
    tpcdi_plot = args.output_dir / "tpcdi_throughput_fair.png"
    plot_tpcdi(tpcdi_plot, scale_factors, metrics, True)
    outputs.append(tpcdi_plot)

    print("metric," + ",".join(f"sf{sf}" for sf in scale_factors))
    for row in rows:
        print(row["metric"] + "," + ",".join(row[f"sf{sf}_increment"] for sf in scale_factors))

    print("\nTPC-DI metrics")
    summary = ["scale_factor", "T_H", "T_I1", "T_I2", "T_I1_raw", "T_I2_raw", "TPC-DI_RPS", "TPC-DI_RPS_increment", "validation"]
    print(",".join(summary))
    for row in tpcdi_rows:
        print(",".join(row[name] for name in summary))

    print()
    for path in outputs:
        print(f"Plot: {path}")
    print(f"ETL time increment table: {args.output_dir / 'etl_time_increment_table.csv'}")
    print(f"Input size increment table: {args.output_dir / 'input_size_increment_table.csv'}")
    print(f"Output size increment table: {args.output_dir / 'output_size_increment_table.csv'}")
    print(f"TPC-DI metrics: {args.output_dir / 'tpcdi_metrics.csv'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
