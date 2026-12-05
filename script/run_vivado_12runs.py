#!/usr/bin/env python3
"""Run the 12 sequential Vivado OOC P&R variants and publish their metrics."""

from __future__ import annotations

import argparse
import csv
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build" / "vivado_ooc"
TCL = ROOT / "script" / "vivado_ooc_impl.tcl"
CSV_PATH = ROOT / "docs" / "benchmarks" / "results.csv"
README_PATH = ROOT / "docs" / "benchmarks" / "README.md"
LICENSE = "/home/asle307/.Xilinx/kingofvivado.lic"

PARTS = {
    "xc7v2000tflg1925-2": {"unit": "Slice", "period": 4.000},
    "xc7vx485tffg1761-2": {"unit": "Slice", "period": 4.000},
    "xck26-sfvc784-2LV-c": {"unit": "CLB", "period": 3.333},
}
VARIANTS = {
    "v1_dsp_bram": {"top": "aead_top_v1_dsp_bram", "cycles": 1.25, "dsp": True, "bram": True},
    "v2_dsp_nobram": {"top": "aead_top_v2_dsp_nobram", "cycles": 1.25, "dsp": True, "bram": False},
    "v3_nodsp_bram": {"top": "aead_top_v3_nodsp_bram", "cycles": 10.0, "dsp": False, "bram": True},
    "v4_nodsp_nobram": {"top": "aead_top_v4_nodsp_nobram", "cycles": 10.0, "dsp": False, "bram": False},
}
CSV_FIELDS = [
    "Part", "Variant", "Slices_or_CLBs", "Unit_Type", "LUT", "LUTRAM", "FF",
    "RAMB36", "RAMB18", "DSP", "URAM", "Target_MHz", "WNS_ns", "WHS_ns",
    "Achieved_MHz", "Cycles_per_16B", "Throughput_Gbps",
    "Throughput_per_Unit_Mbps", "Report_Dir",
]
REPORTS = [
    "utilization.rpt", "utilization_hier.rpt", "timing_summary.rpt",
    "timing_paths.rpt", "metrics.txt",
]


def fnum(value: str) -> float:
    return float(value.replace(",", "").strip())


def report_rows(path: Path) -> dict[str, float]:
    rows: dict[str, float] = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) < 2:
            continue
        label = cells[0].rstrip("* ").strip()
        try:
            value = fnum(cells[1])
        except ValueError:
            continue
        rows.setdefault(label.rstrip("*").casefold(), value)
    return rows


def lookup(rows: dict[str, float], *labels: str, default: float | None = None) -> float:
    for label in labels:
        if label.casefold() in rows:
            return rows[label.casefold()]
    if default is not None:
        return default
    raise ValueError(f"utilization report is missing resource row: {labels}")


def parse_metrics(out_dir: Path, part: str) -> dict:
    util = report_rows(out_dir / "utilization.rpt")
    text = (out_dir / "metrics.txt").read_text(encoding="utf-8")
    metrics = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    unit = PARTS[part]["unit"]
    unit_count = lookup(util, unit)
    lut_name = "Slice LUTs" if unit == "Slice" else "CLB LUTs"
    ff_name = "Slice Registers" if unit == "Slice" else "CLB Registers"
    return {
        "unit_count": unit_count,
        "lut": lookup(util, lut_name, "Slice LUTs*", "CLB LUTs*"),
        "lutram": lookup(util, "LUT as Memory", default=0),
        "ff": lookup(util, ff_name),
        "ramb36": lookup(util, "RAMB36/FIFO", "RAMB36", default=0),
        "ramb18": lookup(util, "RAMB18", default=0),
        "dsp": lookup(util, "DSPs", "DSP", default=0),
        "uram": lookup(util, "URAM", "URAMs", default=0),
        "period_ns": fnum(metrics["period_ns"]),
        "wns_ns": fnum(metrics["wns_ns"]),
        "whs_ns": fnum(metrics["whs_ns"]),
        "setup_startpoint": metrics.get("setup_startpoint", "unknown"),
        "setup_endpoint": metrics.get("setup_endpoint", "unknown"),
        "setup_datapath_delay_ns": fnum(metrics.get("setup_datapath_delay_ns", "0")),
        "hold_startpoint": metrics.get("hold_startpoint", "unknown"),
        "hold_endpoint": metrics.get("hold_endpoint", "unknown"),
    }


def resources_valid(metrics: dict, variant: str) -> tuple[bool, str]:
    spec = VARIANTS[variant]
    expected = []
    if spec["dsp"] and metrics["dsp"] <= 0:
        expected.append("DSP > 0")
    if not spec["dsp"] and metrics["dsp"] != 0:
        expected.append("DSP == 0")
    if spec["bram"] and metrics["ramb36"] + metrics["ramb18"] <= 0:
        expected.append("BRAM > 0")
    if not spec["bram"] and metrics["ramb36"] + metrics["ramb18"] != 0:
        expected.append("BRAM == 0")
    if metrics["uram"] != 0:
        expected.append("URAM == 0")
    return not expected, ", ".join(expected)


def closed(metrics: dict, valid_resources: bool) -> bool:
    return valid_resources and metrics["wns_ns"] >= 0.050 and metrics["whs_ns"] >= 0.0


def write_summary(run_dir: Path, summary: dict) -> None:
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")


def launch(part: str, variant: str, period: float, attempt: int) -> dict:
    top = VARIANTS[variant]["top"]
    run_dir = BUILD / part / variant
    attempt_dir = run_dir / f"attempt_{attempt:02d}_T{period:.3f}ns"
    suffix = 1
    while attempt_dir.exists():
        attempt_dir = run_dir / f"attempt_{attempt:02d}_T{period:.3f}ns_{suffix}"
        suffix += 1
    attempt_dir.mkdir(parents=True)
    target_mhz = 1000.0 / period
    print(
        f"[START] {part} {variant} attempt {attempt}/3: target {target_mhz:.3f} MHz "
        f"({period:.3f} ns), reports {attempt_dir.relative_to(ROOT)}",
        flush=True,
    )

    env = os.environ.copy()
    env.pop("DISPLAY", None)
    env["XILINXD_LICENSE_FILE"] = LICENSE
    command = [
        "nice", "-n", "15", "ionice", "-c", "3", "vivado",
        "-mode", "batch", "-nojournal", "-log", str(attempt_dir / "vivado.log"),
        "-source", str(TCL), "-tclargs", top, part, f"{period:.3f}", variant, str(attempt_dir),
    ]
    with (attempt_dir / "console.log").open("w", encoding="utf-8") as log:
        process = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
    if process.returncode != 0:
        raise RuntimeError(
            f"Vivado failed (exit {process.returncode}); inspect "
            f"{attempt_dir.relative_to(ROOT)}/vivado.log"
        )

    metrics = parse_metrics(attempt_dir, part)
    valid, reason = resources_valid(metrics, variant)
    result = {
        "attempt": attempt,
        "period_ns": period,
        "target_mhz": target_mhz,
        "metrics": metrics,
        "resources_valid": valid,
        "resource_error": reason,
        "closed": closed(metrics, valid),
        "attempt_dir": str(attempt_dir.relative_to(ROOT)),
    }
    if not valid:
        raise RuntimeError(f"primitive enforcement failed for {variant}: {reason}")
    print(
        f"[DONE] {part} {variant} attempt {attempt}: WNS {metrics['wns_ns']:+.3f} ns, "
        f"WHS {metrics['whs_ns']:+.3f} ns, resources enforced={valid}",
        flush=True,
    )
    return result


def valid_cached(run_dir: Path, part: str, variant: str) -> dict | None:
    path = run_dir / "summary.json"
    if not path.exists():
        return None
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        metrics = value["metrics"]
        valid, _ = resources_valid(metrics, variant)
        if value.get("status") == "CLOSED" and valid and closed(metrics, valid):
            return value
    except (KeyError, ValueError, TypeError, json.JSONDecodeError):
        return None
    return None


def run_job(part: str, variant: str, force: bool, period_override: float | None = None) -> dict:
    run_dir = BUILD / part / variant
    if not force:
        cached = valid_cached(run_dir, part, variant)
        if cached is not None:
            print(f"[SKIP] {part} {variant}: cached CLOSED result meets timing/resource limits", flush=True)
            return cached

    attempts: list[dict] = []
    period = period_override if period_override is not None else PARTS[part]["period"]
    first = launch(part, variant, period, 1)
    attempts.append(first)
    best = first if first["closed"] else None

    if first["metrics"]["wns_ns"] >= 0.350 and first["metrics"]["whs_ns"] >= 0.0:
        pushed = round(max(2.000, period - first["metrics"]["wns_ns"] + 0.080), 3)
        if pushed < period:
            second = launch(part, variant, pushed, 2)
            attempts.append(second)
            if second["closed"] and (best is None or second["period_ns"] < best["period_ns"]):
                best = second
            elif not second["closed"] and len(attempts) < 3:
                pullback = round(second["period_ns"] - second["metrics"]["wns_ns"] + 0.090, 3)
                if best is None or pullback < best["period_ns"] - 0.050:
                    third = launch(part, variant, pullback, 3)
                    attempts.append(third)
                    if third["closed"] and (best is None or third["period_ns"] < best["period_ns"]):
                        best = third
    elif not first["closed"]:
        next_period = round(max(1.000, period - first["metrics"]["wns_ns"] + 0.120), 3)
        second = launch(part, variant, next_period, 2)
        attempts.append(second)
        if second["closed"]:
            best = second
        elif len(attempts) < 3:
            next_period = round(max(1.000, second["period_ns"] - second["metrics"]["wns_ns"] + 0.120), 3)
            third = launch(part, variant, next_period, 3)
            attempts.append(third)
            if third["closed"]:
                best = third

    chosen = best or attempts[-1]
    status = "CLOSED" if best is not None else "OPEN"
    metrics = chosen["metrics"]
    summary = {
        "status": status,
        "part": part,
        "variant": variant,
        "top": VARIANTS[variant]["top"],
        "metrics": metrics,
        "target_mhz": chosen["target_mhz"],
        "achieved_mhz": chosen["target_mhz"] if status == "CLOSED" else None,
        "fmax_est_mhz": 1000.0 / (chosen["period_ns"] - metrics["wns_ns"])
        if chosen["period_ns"] - metrics["wns_ns"] > 0 else None,
        "cycles_per_16B": VARIANTS[variant]["cycles"],
        "attempts": attempts,
        "best_attempt_dir": chosen["attempt_dir"],
        "resource_enforcement": "PASS" if chosen["resources_valid"] else "FAIL",
    }
    write_summary(run_dir, summary)
    return summary


def report_relative(attempt_dir: str, filename: str) -> str:
    target = Path("../..") / attempt_dir / filename
    return target.as_posix()


def csv_row(part: str, variant: str, summary: dict) -> dict:
    m = summary["metrics"]
    mhz = summary["achieved_mhz"]
    cycles = summary["cycles_per_16B"]
    throughput = 128.0 * mhz / cycles / 1000.0
    per_unit = throughput * 1000.0 / m["unit_count"]
    return {
        "Part": part,
        "Variant": variant,
        "Slices_or_CLBs": int(round(m["unit_count"])),
        "Unit_Type": PARTS[part]["unit"],
        "LUT": int(round(m["lut"])),
        "LUTRAM": int(round(m["lutram"])),
        "FF": int(round(m["ff"])),
        "RAMB36": int(round(m["ramb36"])),
        "RAMB18": int(round(m["ramb18"])),
        "DSP": int(round(m["dsp"])),
        "URAM": int(round(m["uram"])),
        "Target_MHz": f"{mhz:.3f}",
        "WNS_ns": f"{m['wns_ns']:.3f}",
        "WHS_ns": f"{m['whs_ns']:.3f}",
        "Achieved_MHz": f"{mhz:.3f}",
        "Cycles_per_16B": f"{cycles:.2f}",
        "Throughput_Gbps": f"{throughput:.6f}",
        "Throughput_per_Unit_Mbps": f"{per_unit:.6f}",
        "Report_Dir": f"build/vivado_ooc/{part}/{variant}",
    }


def publish(summaries: dict[tuple[str, str], dict]) -> None:
    CSV_PATH.parent.mkdir(parents=True, exist_ok=True)
    rows = []
    for part in PARTS:
        for variant in VARIANTS:
            summary = summaries.get((part, variant)) or valid_cached(BUILD / part / variant, part, variant)
            if summary and summary.get("status") == "CLOSED":
                rows.append(csv_row(part, variant, summary))
    with CSV_PATH.open("w", newline="", encoding="utf-8") as output:
        writer = csv.DictWriter(output, fieldnames=CSV_FIELDS)
        writer.writeheader()
        writer.writerows(rows)

    lines = [
        "# Vivado OOC Place & Route benchmark",
        "",
        "Fresh non-project out-of-context implementation results for the four DMA variants. "
        "Closed rows require post-route WNS ≥ +0.050 ns, WHS ≥ 0.000 ns, and the requested "
        "DSP/BRAM/URAM mapping. Throughput uses the closed target clock, not estimated Fmax.",
        "",
        "The 7-series results use Slices as the primary unit. The Kria xck26 result uses CLBs; "
        "LUT, FF, DSP and BRAM counts are shown alongside it.",
        "",
        "## Results",
        "",
        "| Part | Variant | Slices / CLBs | LUT | LUTRAM | FF | RAMB36 | RAMB18 | DSP | URAM | Target MHz | WNS ns | WHS ns | Cycles / 16B | Gbps | Mbps / unit | Reports |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|",
    ]
    for row in rows:
        report = row["Report_Dir"]
        summary = summaries.get((row["Part"], row["Variant"])) or valid_cached(
            BUILD / row["Part"] / row["Variant"], row["Part"], row["Variant"]
        )
        attempt = summary["best_attempt_dir"]
        links = ", ".join(
            f"[{Path(filename).stem}]({report_relative(attempt, filename)})" for filename in REPORTS
        )
        lines.append(
            f"| {row['Part']} | {row['Variant']} | {row['Slices_or_CLBs']} | {row['LUT']} | "
            f"{row['LUTRAM']} | {row['FF']} | {row['RAMB36']} | {row['RAMB18']} | "
            f"{row['DSP']} | {row['URAM']} | {row['Target_MHz']} | {row['WNS_ns']} | "
            f"{row['WHS_ns']} | {row['Cycles_per_16B']} | {row['Throughput_Gbps']} | "
            f"{row['Throughput_per_Unit_Mbps']} | {links} |"
        )
    if len(rows) != len(PARTS) * len(VARIANTS):
        lines.extend(["", f"**Closed implementations available: {len(rows)} of 12.**"])

    lines.extend([
        "",
        "## XC7VX485T comparison with Serrano et al. (2022)",
        "",
        "Reference: 948 Mbps, 3,034 Slices, 166 MHz, and 0.3125 Mbps/Slice. "
        "Speedup is measured throughput / 948 Mbps; efficiency factor is measured Mbps/Slice / 0.3125.",
        "",
        "| Variant | Throughput Mbps | Speedup vs reference | Mbps/Slice | Efficiency factor |",
        "|---|---:|---:|---:|---:|",
    ])
    for variant in VARIANTS:
        row = next((item for item in rows if item["Part"] == "xc7vx485tffg1761-2" and item["Variant"] == variant), None)
        if row:
            mbps = float(row["Throughput_Gbps"]) * 1000.0
            eff = float(row["Throughput_per_Unit_Mbps"])
            lines.append(f"| {variant} | {mbps:.3f} | {mbps / 948.0:.4f}× | {eff:.6f} | {eff / 0.3125:.4f}× |")
        else:
            lines.append(f"| {variant} | pending | pending | pending | pending |")

    lines.extend([
        "",
        "## Post-route critical paths",
        "",
        "The path endpoints below come from `get_timing_paths` after the final route/physical-optimization pass. "
        "Open the linked timing path report for the full routed path detail.",
        "",
        "| Part | Variant | WNS ns | Startpoint | Endpoint | Data path delay ns | Timing paths |",
        "|---|---|---:|---|---|---:|---|",
    ])
    for part in PARTS:
        for variant in VARIANTS:
            summary = summaries.get((part, variant)) or valid_cached(BUILD / part / variant, part, variant)
            if not summary:
                continue
            m = summary["metrics"]
            path_link = report_relative(summary["best_attempt_dir"], "timing_paths.rpt")
            lines.append(
                f"| {part} | {variant} | {m['wns_ns']:+.3f} | `{m['setup_startpoint']}` | "
                f"`{m['setup_endpoint']}` | {m['setup_datapath_delay_ns']:.3f} | [timing_paths]({path_link}) |"
            )
    lines.extend([
        "",
        "`Fmax_est = 1000 / (period_ns - WNS_ns)` is retained in each `summary.json` for analysis only. "
        "It is not used for the conservative achieved clock or throughput in this report.",
        "",
    ])
    README_PATH.write_text("\n".join(lines), encoding="utf-8")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--part", choices=PARTS, help="run only this FPGA part")
    parser.add_argument("--variant", choices=VARIANTS, help="run only this implementation variant")
    parser.add_argument("--period", type=float, default=None, help="override initial clock period in ns")
    parser.add_argument("--force", action="store_true", help="rerun even a cached CLOSED result")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    selected_parts = [args.part] if args.part else list(PARTS)
    selected_variants = [args.variant] if args.variant else list(VARIANTS)
    summaries: dict[tuple[str, str], dict] = {}
    failures: list[str] = []
    for part in selected_parts:
        for variant in selected_variants:
            try:
                summaries[(part, variant)] = run_job(part, variant, args.force, args.period)
            except (RuntimeError, OSError, ValueError, KeyError) as exc:
                print(f"[FAIL] {part} {variant}: {exc}", file=sys.stderr, flush=True)
                failures.append(f"{part}/{variant}: {exc}")
    publish(summaries)
    print(f"Wrote {CSV_PATH.relative_to(ROOT)} and {README_PATH.relative_to(ROOT)}", flush=True)
    if failures:
        print("Failed jobs:", *failures, sep="\n  ", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
