"""Ensure imported campaigns fail before fetching sources or deleting targets."""

import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ShellBenchmarkPreflightTests(unittest.TestCase):
    def run_harness(self, target, logs):
        env = {
            key: value
            for key, value in os.environ.items()
            if not key.startswith(("BENCHMARK_", "BOOT_"))
        }
        env.update(
            TARGET_ROOT=str(target),
            LOGDIR=str(logs),
            RUNS="1",
            MAX_ATTEMPTS="1",
            BENCHMARK_MIN_AVAILABLE_KIB="999999999999",
        )
        return subprocess.run(
            ["/bin/bash", str(ROOT / "scripts/time-shell-e2e.sh")],
            env=env,
            text=True,
            capture_output=True,
            timeout=15,
            check=False,
        )

    def test_dot_segments_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            logs = Path(directory) / "logs"
            target = "/private/tmp/nixpkgs-darwin-bootstrap-shell-test/../outside"
            result = self.run_harness(target, logs)
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertIn("direct child", result.stderr)
            self.assertFalse(logs.exists())

    def test_low_disk_preserves_existing_target(self):
        with tempfile.TemporaryDirectory(
            prefix="nixpkgs-darwin-bootstrap-shell-test-", dir="/private/tmp"
        ) as directory:
            target = Path(directory)
            marker = target / "keep"
            marker.write_text("previous build\n")
            with tempfile.TemporaryDirectory() as log_directory:
                logs = Path(log_directory) / "logs"
                result = self.run_harness(target, logs)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("requires at least", result.stderr)
                self.assertEqual(marker.read_text(), "previous build\n")
                self.assertTrue((logs / "disk-headroom.tsv").is_file())
                self.assertFalse((logs / "runs.tsv").exists())


if __name__ == "__main__":
    unittest.main()
