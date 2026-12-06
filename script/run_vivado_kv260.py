#!/usr/bin/env python3
"""Route the KV260 AEAD cores via vivado/vivado_ooc_impl.tcl in batch mode."""

from __future__ import annotations

import argparse
import csv
import json
import math
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TCL = ROOT / "vivado" / "vivado_ooc_impl.tcl"
PART = "xck26-sfvc784-2LV-c"
BUILD = ROOT / "build" / "vivado_ooc" / PART
CSV_PATH = BUILD.parent / "results.csv"
PUBLISH_PATH = ROOT / "docs" / "benchmarks" / "results.csv"
VARIANTS = {
    "dsp": {"top": "aead_top_dsp", "cycles": 1.25, "period": 3.333, "dsp": 40, "limit": 2},
    "nodsp": {"top": "aead_top_nodsp", "cycles": 10.0, "period": 3.333, "dsp": 0, "limit": 3},
}
# Cache dependencies follow the elaborated top, not the full Tcl read_verilog list.
SHARED_RTL = ("chacha20/cc20_qr.v", "top/aead_dma.v")
VARIANT_RTL = {
    "dsp": (
        "chacha20/cc20_d4.v", "chacha20/cc20_round.v", "poly1305/p1305_dsp_mac.v",
        "aead/aead_ks_fifo.v", "aead/aead_engine_dsp.v", "top/aead_top_dsp.v",
    ),
    "nodsp": (
        "chacha20/cc20_2qr.v", "poly1305/p1305_nodsp.v", "poly1305/p1305_nodsp_heaps.v",
        "poly1305/p1305_nodsp_tables.v", "aead/aead_engine_nodsp.v", "top/aead_top_nodsp.v",
    ),
}
CSV_FIELDS = [
    "Part", "Variant", "Slices_or_CLBs", "Unit_Type", "LUT", "LUTRAM", "FF",
    "RAMB36", "RAMB18", "DSP", "URAM", "Target_MHz", "WNS_ns", "WHS_ns",
    "Achieved_MHz", "Cycles_per_16B", "Throughput_Gbps",
    "Throughput_per_Unit_Mbps", "Report_Dir",
]
REPORTS = ["utilization.rpt", "utilization_hier.rpt", "timing_summary.rpt", "timing_paths.rpt", "metrics.txt"]
MIN_WNS = 0.050
MIN_DSP_MHZ = 300.0


class VivadoLicenseError(RuntimeError):
    pass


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
        rows.setdefault(label.casefold(), value)
    return rows


def lookup(rows: dict[str, float], *labels: str) -> float:
    for label in labels:
        if label.casefold() in rows:
            return rows[label.casefold()]
    raise ValueError(f"utilization report is missing resource row: {labels}")


def parse_metrics(out_dir: Path) -> dict:
    util = report_rows(out_dir / "utilization.rpt")
    text = (out_dir / "metrics.txt").read_text(encoding="utf-8")
    values = dict(line.split("=", 1) for line in text.splitlines() if "=" in line)
    metrics = {
        "unit_count": lookup(util, "CLB"),
        "lut": lookup(util, "CLB LUTs"),
        "lutram": lookup(util, "LUT as Memory"),
        "ff": lookup(util, "CLB Registers"),
        "ramb36": lookup(util, "RAMB36/FIFO", "RAMB36"),
        "ramb18": lookup(util, "RAMB18"),
        "dsp": lookup(util, "DSPs", "DSP"),
        "uram": lookup(util, "URAM", "URAMs"),
    }
    for name in ("period_ns", "wns_ns", "whs_ns", "setup_datapath_delay_ns"):
        metrics[name] = fnum(values[name])
    for name in ("setup_startpoint", "setup_endpoint", "hold_startpoint", "hold_endpoint"):
        metrics[name] = values[name]
    if not all(math.isfinite(metrics[name]) for name in ("period_ns", "wns_ns", "whs_ns")):
        raise ValueError(f"non-finite timing in {out_dir / 'metrics.txt'}")
    return metrics


def resource_error(metrics: dict, variant: str) -> str:
    expected = {"dsp": VARIANTS[variant]["dsp"], "ramb36": 0, "ramb18": 0, "uram": 0}
    return ", ".join(
        f"{name} == {count} (got {metrics[name]:g})"
        for name, count in expected.items() if metrics[name] != count
    )


def closed(metrics: dict) -> bool:
    return metrics["wns_ns"] >= MIN_WNS and metrics["whs_ns"] >= 0.0


def launch(variant: str, period: float, attempt: int) -> dict:
    spec = VARIANTS[variant]
    run_dir = BUILD / variant
    label = f"attempt_{attempt:02d}_T{period:.3f}ns"
    attempt_dir = run_dir / label
    suffix = 1
    while attempt_dir.exists():
        attempt_dir = run_dir / f"{label}_{suffix}"
        suffix += 1
    attempt_dir.mkdir(parents=True)
    relative = str(attempt_dir.relative_to(ROOT))
    print(f"[START] {variant} {attempt}/{spec['limit']}: {1000 / period:.3f} MHz ({period:.3f} ns), {relative}", flush=True)

    env = os.environ.copy()
    env.pop("DISPLAY", None)
    command = [
        "nice", "-n", "15", "ionice", "-c", "3", "vivado",
        "-mode", "batch", "-nojournal", "-log", str(attempt_dir / "vivado.log"),
        "-source", str(TCL), "-tclargs", spec["top"], PART, f"{period:.3f}", variant, str(attempt_dir),
    ]
    console = attempt_dir / "console.log"
    with console.open("w", encoding="utf-8") as log:
        process = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
    if process.returncode != 0:
        failure = f"Vivado failed (exit {process.returncode}); inspect {relative}/console.log"
        for line in console.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("ERROR:") and any(message in line.casefold() for message in (
                "common 17-345", "valid license was not found", "failed to obtain a license",
            )):
                raise VivadoLicenseError(f"{line}; inspect {relative}/console.log")
        raise RuntimeError(failure)

    metrics = parse_metrics(attempt_dir)
    if metrics["period_ns"] != period:
        raise ValueError(f"reported period does not match {period:.3f} ns: {relative}")
    error = resource_error(metrics, variant)
    status = "RESOURCE_FAIL" if error else "CLOSED" if closed(metrics) else "OPEN"
    print(f"[DONE] {variant} {attempt}: {status}, WNS {metrics['wns_ns']:+.3f} ns, "
          f"WHS {metrics['whs_ns']:+.3f} ns, DSP {metrics['dsp']:g}", flush=True)
    return {"period_ns": period, "metrics": metrics, "closed": status == "CLOSED",
            "resource_error": error, "attempt_dir": relative}


def next_period(attempts: list[dict], best: dict | None) -> float | None:
    latest = attempts[-1]
    period, m = latest["period_ns"], latest["metrics"]
    if best is None:
        # Hold is not directly improved by period; a new target may alter the route.
        candidate = period + max(0.050, 0.120 - m["wns_ns"])
    else:
        upper = best["period_ns"]
        failed_faster = [a["period_ns"] for a in attempts if not a["closed"] and a["period_ns"] < upper]
        if failed_faster:
            candidate = (upper + max(failed_faster)) / 2
        else:
            # Small setup allowance for implementation changes between runs.
            candidate = upper - best["metrics"]["wns_ns"] + 0.080
        if candidate > upper - 0.005:
            return None
    candidate = round(max(0.001, candidate), 3)
    return candidate if all(a["period_ns"] != candidate for a in attempts) else None


def valid_cached(variant: str) -> dict | None:
    path = BUILD / variant / "summary.json"
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        report_dir = ROOT / value["best_attempt_dir"]
        spec = VARIANTS[variant]
        if (value["status"] != "CLOSED" or value["part"] != PART or value["variant"] != variant
                or value["top"] != spec["top"] or value["cycles_per_16B"] != spec["cycles"]):
            return None
        oldest = min((report_dir / name).stat().st_mtime_ns for name in REPORTS)
        rtl = [ROOT / "rtl" / name for name in (*SHARED_RTL, *VARIANT_RTL[variant])]
        if any(source.stat().st_mtime_ns > oldest for source in [TCL, *rtl]):
            return None
        metrics = parse_metrics(report_dir)
        target_mhz = 1000.0 / metrics["period_ns"]
        if variant == "dsp" and target_mhz < MIN_DSP_MHZ:
            return None
        if (metrics == value["metrics"] and target_mhz == value["achieved_mhz"]
                and not resource_error(metrics, variant) and closed(metrics)):
            return value
    except (KeyError, OSError, ValueError, TypeError, ZeroDivisionError):
        pass
    return None


def run_job(variant: str, force: bool, period_override: float | None) -> dict:
    if not force and period_override is None and (cached := valid_cached(variant)) is not None:
        print(f"[SKIP] {variant}: cached CLOSED result", flush=True)
        return cached

    spec = VARIANTS[variant]
    period = period_override if period_override is not None else spec["period"]
    attempts = []
    best = None
    for attempt in range(1, spec["limit"] + 1):
        result = launch(variant, period, attempt)
        attempts.append(result)
        if result["resource_error"]:
            break
        if result["closed"] and (best is None or period < best["period_ns"]):
            best = result
        # DSP is a hard 300 MHz gate; only probe faster once if it closes with margin.
        if variant == "dsp" and (not result["closed"] or result["metrics"]["wns_ns"] < 0.200):
            break
        period = next_period(attempts, best)
        if period is None:
            break

    resource_failure = attempts[-1]["resource_error"]
    chosen = attempts[-1] if resource_failure else best or attempts[-1]
    metrics = chosen["metrics"]
    target_mhz = 1000.0 / chosen["period_ns"]
    meets_target = best is not None and not resource_failure and (variant != "dsp" or target_mhz >= MIN_DSP_MHZ)
    estimated_period = chosen["period_ns"] - metrics["wns_ns"]
    summary = {
        "status": "RESOURCE_FAIL" if resource_failure else "CLOSED" if meets_target else "OPEN",
        "part": PART,
        "variant": variant,
        "top": spec["top"],
        "metrics": metrics,
        "target_mhz": target_mhz,
        "achieved_mhz": target_mhz if meets_target else None,
        "fmax_est_mhz": 1000.0 / estimated_period if estimated_period > 0 else None,
        "cycles_per_16B": spec["cycles"],
        "attempts": attempts,
        "best_attempt_dir": chosen["attempt_dir"],
        "resource_enforcement": resource_failure or "PASS",
    }
    (BUILD / variant / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary


def csv_row(summary: dict) -> dict:
    m = summary["metrics"]
    mhz = summary["achieved_mhz"]
    cycles = summary["cycles_per_16B"]
    throughput = 128.0 * mhz / cycles / 1000.0
    return {
        "Part": PART,
        "Variant": summary["variant"],
        "Slices_or_CLBs": int(m["unit_count"]),
        "Unit_Type": "CLB",
        **{field: int(m[field.lower()]) for field in ("LUT", "LUTRAM", "FF", "RAMB36", "RAMB18", "DSP", "URAM")},
        "Target_MHz": f"{mhz:.3f}",
        "WNS_ns": f"{m['wns_ns']:.3f}",
        "WHS_ns": f"{m['whs_ns']:.3f}",
        "Achieved_MHz": f"{mhz:.3f}",
        "Cycles_per_16B": f"{cycles:.2f}",
        "Throughput_Gbps": f"{throughput:.6f}",
        "Throughput_per_Unit_Mbps": f"{throughput * 1000 / m['unit_count']:.6f}",
        "Report_Dir": summary["best_attempt_dir"],
    }


def write_csv(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="", encoding="utf-8") as output:
        writer = csv.DictWriter(output, fieldnames=CSV_FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(f"Wrote {path.relative_to(ROOT)}", flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, epilog="Local CSV: build/vivado_ooc/results.csv.",
    )
    parser.add_argument("--variant", choices=VARIANTS, help="run only this implementation variant")
    parser.add_argument("--period", type=float, help="override initial clock period in ns")
    parser.add_argument("--force", action="store_true", help="rerun even a cached CLOSED result")
    parser.add_argument(
        "--publish", action="store_true",
        help="update docs/benchmarks/results.csv only if both variants close setup and hold "
             "timing and meet resource limits",
    )
    args = parser.parse_args()
    if args.period is not None:
        if not math.isfinite(args.period) or round(args.period, 3) <= 0:
            parser.error("--period must be a positive finite period at 1 ps precision")
        args.period = round(args.period, 3)

    rows = []
    metrics_by_variant = {}
    failed = False
    for variant in VARIANTS:
        try:
            if args.variant is None or variant == args.variant:
                summary = run_job(variant, args.force, args.period)
                if summary["status"] == "RESOURCE_FAIL":
                    raise RuntimeError(f"primitive enforcement failed: {summary['resource_enforcement']}; "
                                       f"inspect {summary['best_attempt_dir']}")
                if summary["status"] != "CLOSED":
                    target = f" at or above {MIN_DSP_MHZ:g} MHz" if variant == "dsp" else ""
                    raise RuntimeError(f"no CLOSED result{target}; inspect {summary['best_attempt_dir']}")
            else:
                summary = valid_cached(variant)
            if summary:
                rows.append(csv_row(summary))
                metrics_by_variant[variant] = summary["metrics"]
        except VivadoLicenseError as exc:
            print(f"[BLOCKED-LICENSE] {variant}: {exc}", file=sys.stderr, flush=True)
            return 2
        except (RuntimeError, OSError, ValueError, KeyError) as exc:
            print(f"[FAIL] {variant}: {exc}", file=sys.stderr, flush=True)
            failed = True
    write_csv(CSV_PATH, rows)
    if args.publish:
        errors = []
        for variant in VARIANTS:
            metrics = metrics_by_variant.get(variant)
            if metrics is None:
                errors.append(f"{variant}: no CLOSED result")
                continue
            if not (metrics["wns_ns"] >= 0.0 and metrics["whs_ns"] >= 0.0):
                errors.append(f"{variant}: negative setup or hold slack "
                              f"(WNS {metrics['wns_ns']:+g} ns, WHS {metrics['whs_ns']:+g} ns)")
            if error := resource_error(metrics, variant):
                errors.append(f"{variant}: {error}")
        if errors:
            print(f"[FAIL] --publish: {'; '.join(errors)}; tracked CSV unchanged", file=sys.stderr)
            return 1
        write_csv(PUBLISH_PATH, rows)
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
