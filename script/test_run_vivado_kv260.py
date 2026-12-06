"""Check OOC CSV publication without running Vivado or writing tracked files."""

import contextlib
import csv
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

_SCRIPT_DIR = str(Path(__file__).resolve().parent)
if _SCRIPT_DIR not in sys.path:
    sys.path.insert(0, _SCRIPT_DIR)

import run_vivado_kv260 as runner


def summary(variant, **overrides):
    return {
        "status": "CLOSED", "variant": variant, "best_attempt_dir": variant,
        "achieved_mhz": 300.0, "cycles_per_16B": runner.VARIANTS[variant]["cycles"],
        "metrics": {
            "unit_count": 100, "lut": 20, "lutram": 0, "ff": 10,
            "dsp": 40 if variant == "dsp" else 0, "ramb36": 0, "ramb18": 0,
            "uram": 0, "wns_ns": 0.0, "whs_ns": 0.0, **overrides,
        },
    }


class PublishTests(unittest.TestCase):
    def run_ooc(self, argv, results, expected_code, error=""):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            local = root / runner.CSV_PATH.relative_to(runner.ROOT)
            tracked = root / runner.PUBLISH_PATH.relative_to(runner.ROOT)
            tracked.parent.mkdir(parents=True)
            tracked.write_bytes(b"baseline\n")
            stderr = io.StringIO()
            with (
                patch.multiple(runner, ROOT=root, CSV_PATH=local, PUBLISH_PATH=tracked),
                patch.object(sys, "argv", ["run_vivado_kv260.py", *argv]),
                patch.object(runner, "run_job", side_effect=lambda variant, *_: results[variant]),
                patch.object(runner, "valid_cached", side_effect=results.get),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(stderr),
            ):
                self.assertEqual(runner.main(), expected_code)
            with local.open(newline="", encoding="utf-8") as output:
                self.assertEqual({row["Variant"] for row in csv.DictReader(output)}, results.keys())
            if "--publish" in argv and expected_code == 0:
                self.assertEqual(tracked.read_bytes(), local.read_bytes())
            else:
                self.assertEqual(tracked.read_bytes(), b"baseline\n")
            if error:
                self.assertIn("--publish", stderr.getvalue())
                self.assertIn(error, stderr.getvalue())

    def test_local_only_by_default(self):
        self.run_ooc([], {v: summary(v) for v in ("dsp", "nodsp")}, 0)

    def test_publish_both_variants(self):
        self.run_ooc(["--publish"], {v: summary(v) for v in ("dsp", "nodsp")}, 0)

    def test_publish_missing_variant(self):
        self.run_ooc(["--publish", "--variant", "dsp"], {"dsp": summary("dsp")}, 1, "nodsp")

    def test_publish_rejects_bad_metrics(self):
        for variant, field, value in (
            ("dsp", "wns_ns", -0.001), ("nodsp", "whs_ns", -0.001),
            ("dsp", "dsp", 39), ("nodsp", "dsp", 1),
            ("dsp", "ramb36", 1), ("nodsp", "ramb18", 1), ("dsp", "uram", 1),
        ):
            with self.subTest(variant=variant, field=field):
                results = {v: summary(v) for v in ("dsp", "nodsp")}
                results[variant] = summary(variant, **{field: value})
                error = "negative setup or hold slack" if field in ("wns_ns", "whs_ns") else field
                self.run_ooc(["--publish"], results, 1, error)


if __name__ == "__main__":
    unittest.main()
