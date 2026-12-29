"""Regression tests for host-side bootstrap review evidence tools."""

from __future__ import annotations

import csv
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import ClassVar

ROOT = Path(__file__).resolve().parents[1]


def run_tool(script: str, *arguments: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(ROOT / "scripts" / script), *arguments],
        check=False,
        capture_output=True,
        text=True,
    )


def write_tsv(path: Path, fields: list[str], rows: list[list[object]]) -> None:
    with path.open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream, delimiter="\t", lineterminator="\n")
        writer.writerow(fields)
        writer.writerows(rows)


class HarnessSourceTests(unittest.TestCase):
    def test_gcc_orchestration_declares_only_named_host_file_tools(self) -> None:
        profile = (ROOT / "nix/scripts/darwin/orchestration-host-deps.nix").read_text()
        for tool in (
            "/bin/cp",
            "/bin/chmod",
            "/bin/mkdir",
            "/bin/rm",
            "/bin/ln",
            "/usr/bin/readlink",
            "/usr/bin/mktemp",
            "/usr/bin/codesign",
        ):
            self.assertIn('"' + tool + '"', profile)
        for forbidden in (
            "(subpath",
            '"/usr/bin"',
            '"/usr/bin/cc"',
            '"/usr/bin/clang"',
            '"/Users"',
        ):
            self.assertNotIn(forbidden, profile)
        for name in (
            "gcc-4.6/all-gcc.nix",
            "gcc-4.6/bootstrap.nix",
            "gcc-4.6/libgcc.nix",
            "gcc-4.6/macho-libgcc.nix",
            "gcc-4.6/cxx.nix",
            "gcc-10/default.nix",
            "gcc-latest/default.nix",
            "gcc-latest/strict.nix",
        ):
            expression = (ROOT / "nix" / name).read_text()
            if "__impureHostDeps" in expression:
                self.assertIn(
                    "__impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;",
                    expression,
                    name,
                )
            self.assertNotIn("__noChroot", expression)
            self.assertNotIn("sandboxProfile =", expression)

    def test_generated_compiler_scripts_do_not_require_host_env(self) -> None:
        for script in ("gcc-4.6/cxx.sh", "gcc-modern/bootstrap-gcc.sh"):
            # The operator-facing source header may use env. Generated scripts
            # in the remainder must use a pinned Bash or the admitted /bin/sh.
            body = (ROOT / "nix/scripts" / script).read_text().split("\n", 1)[1]
            self.assertNotIn("#!/usr/bin/env", body, script)

    def test_libgcc_wrapper_keeps_prepared_headers_without_ambient_search(self) -> None:
        wrapper = ROOT / "nix/scripts/gcc-4.6/xgcc-wrapper.sh"
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            compiler = work / "cc1"
            compiler.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            compiler.chmod(0o755)
            source = work / "input.c"
            source.write_text("int x;\n")
            headers = work / "prepared-headers"
            headers.mkdir()
            for mode in ("-E", "-S"):
                result = subprocess.run(
                    ["bash", str(wrapper), mode, "-isystem", str(headers), str(source)],
                    cwd=work,
                    text=True,
                    capture_output=True,
                    check=False,
                    env={
                        **os.environ,
                        "GCC46_PHASE36_CC1": str(compiler),
                        "GCC46_PHASE36_AS": "/must-not-run",
                        "GCC46_PHASE36_VERSION": "4.6.4",
                    },
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                arguments = result.stdout.splitlines()
                self.assertEqual(arguments.count("-nostdinc"), 1)
                self.assertEqual(
                    arguments[arguments.index("-isystem") + 1], str(headers)
                )
                self.assertIn(str(source), arguments)

    def test_cpp_probe_rejects_an_unexpected_search_path(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            tools = root / "libexec/gcc/x86_64-apple-darwin/4.6.4"
            tools.mkdir(parents=True)
            for name in ("xgcc", "g++"):
                compiler = tools / name
                compiler.write_text(
                    "#!/bin/sh\n"
                    "echo '#include <...> search starts here:' >&2\n"
                    "echo ' headers' >&2\n"
                    + ("echo ' /unexpected/include' >&2\n" if name == "g++" else "")
                    + "echo 'End of search list.' >&2\n"
                )
                compiler.chmod(0o755)
            result = subprocess.run(
                [
                    "bash",
                    str(ROOT / "nix/scripts/gcc-4.6/cxx.sh"),
                    "src",
                    directory,
                    "headers",
                    "4.6.4",
                    "sdk",
                    "missing-recipe",
                ],
                cwd=root,
                env={**os.environ, "out": str(root / "out")},
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(
                "unexpected cc include directory: /unexpected/include", result.stderr
            )

    def test_observed_redline_workers_are_background_noise(self) -> None:
        command = r"""
ps() {
  printf '%s\n' \
    '44.0 /Users/example/Git/redline/target/debug/redline-chain-worker' \
    '3.5 /Users/example/Git/redline/target/debug/redline-indexer' \
    '2.0 /Users/example/Git/redline/target/debug/redline-projector' \
    '1.5 /Users/example/Git/redline/target/debug/redline-analytics-projector' \
    '99.0 /usr/bin/unrelated-workload'
}
source "$1"
benchmark_background_cpu
"""
        result = subprocess.run(
            [
                "/bin/bash",
                "-c",
                command,
                "test",
                str(ROOT / "scripts" / "benchmark-lib.sh"),
            ],
            check=False,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "51.0")

    def test_disk_evidence_pins_macos_df(self) -> None:
        scripts = [
            "benchmark-lib.sh",
            "time-nix-e2e.sh",
            "time-shell-e2e.sh",
        ]
        for script in scripts:
            text = (ROOT / "scripts" / script).read_text(encoding="utf-8")
            self.assertIn("/bin/df ", text, script)
            for number, line in enumerate(text.splitlines(), 1):
                self.assertFalse(
                    line.lstrip().startswith("df "),
                    f"{script}:{number} uses PATH-dependent df",
                )


class TimingSummaryTests(unittest.TestCase):
    def test_complete_metrics_are_accepted(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fields = ["stage", "exit_code", "elapsed_seconds", "output_bytes"]
            write_tsv(root / "01.tsv", fields, [["compiler", 0, 2.0, 100]])
            write_tsv(root / "02.tsv", fields, [["compiler", 0, 4.0, 100]])
            output = root / "summary.tsv"
            result = run_tool(
                "summarize-timings.py",
                "--input-glob",
                str(root / "*.tsv"),
                "--output",
                str(output),
                "--expected-samples",
                "2",
                "--one-sample-per-input",
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            with output.open(newline="", encoding="utf-8") as stream:
                row = next(csv.DictReader(stream, delimiter="\t"))
            self.assertEqual(row["valid_samples"], "2")
            self.assertEqual(row["median_seconds"], "3.000000000")
            self.assertEqual(row["median_output_bytes"], "100.000000000")

    def test_metric_column_missing_from_one_input_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write_tsv(
                root / "01.tsv",
                ["stage", "exit_code", "elapsed_seconds", "output_bytes"],
                [["compiler", 0, 2.0, 100]],
            )
            write_tsv(
                root / "02.tsv",
                ["stage", "exit_code", "elapsed_seconds"],
                [["compiler", 0, 4.0]],
            )
            result = run_tool(
                "summarize-timings.py",
                "--input-glob",
                str(root / "*.tsv"),
                "--output",
                str(root / "summary.tsv"),
                "--expected-samples",
                "2",
                "--one-sample-per-input",
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("declared metric output_bytes has 1 samples", result.stderr)


class ProcessSummaryTests(unittest.TestCase):
    fields: ClassVar[list[str]] = [
        "timestamp",
        "pid",
        "ppid",
        "ps_cpu_percent",
        "rss_kib",
        "command",
    ]

    def test_nonempty_inputs_are_accepted(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write_tsv(
                root / "01.processes.tsv",
                self.fields,
                [["2026-08-09T00:00:00-07:00", 10, 1, 50.0, 1024, "/bin/gcc -c x.c"]],
            )
            output = root / "summary.tsv"
            result = run_tool(
                "summarize-process-snapshots.py",
                "--input-glob",
                str(root / "*.processes.tsv"),
                "--output",
                str(output),
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            with output.open(newline="", encoding="utf-8") as stream:
                row = next(csv.DictReader(stream, delimiter="\t"))
            self.assertEqual(row["process_key"], "gcc")
            self.assertEqual(row["role_hint"], "measured-workload-likely")

    def test_header_only_input_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write_tsv(root / "01.processes.tsv", self.fields, [])
            write_tsv(
                root / "02.processes.tsv",
                self.fields,
                [["2026-08-09T00:00:00-07:00", 10, 1, 50.0, 1024, "/bin/gcc -c x.c"]],
            )
            result = run_tool(
                "summarize-process-snapshots.py",
                "--input-glob",
                str(root / "*.processes.tsv"),
                "--output",
                str(root / "summary.tsv"),
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("process snapshot input is empty", result.stderr)

    def test_background_roles_preserve_fsevents_for_review(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            write_tsv(
                root / "01.processes.tsv",
                self.fields,
                [
                    [
                        "2026-08-09T00:00:00-07:00",
                        10,
                        1,
                        10.0,
                        1024,
                        "/usr/libexec/fseventsd",
                    ],
                    [
                        "2026-08-09T00:00:00-07:00",
                        11,
                        1,
                        20.0,
                        2048,
                        "/Applications/Docker.app/Contents/MacOS/com.docker.backend services",
                    ],
                    [
                        "2026-08-09T00:00:00-07:00",
                        12,
                        1,
                        30.0,
                        4096,
                        "/usr/bin/python3 /opt/borgbackup/bin/borg create archive",
                    ],
                    [
                        "2026-08-09T00:00:00-07:00",
                        13,
                        1,
                        40.0,
                        8192,
                        "/Users/example/redline-chain-worker",
                    ],
                ],
            )
            output = root / "summary.tsv"
            result = run_tool(
                "summarize-process-snapshots.py",
                "--input-glob",
                str(root / "*.processes.tsv"),
                "--output",
                str(output),
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            with output.open(newline="", encoding="utf-8") as stream:
                rows = {
                    row["process_key"]: row["role_hint"]
                    for row in csv.DictReader(stream, delimiter="\t")
                }
            self.assertEqual(rows["fseventsd"], "unclassified-review-required")
            self.assertEqual(
                rows["com.docker.backend"],
                "known-background-rejection-class",
            )
            self.assertEqual(rows["python3"], "known-background-rejection-class")
            self.assertEqual(
                rows["redline-chain-worker"],
                "known-background-rejection-class",
            )


class SystemStateSummaryTests(unittest.TestCase):
    def test_disk_vm_swap_and_pressure_deltas(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            profile = root / "nix-e2e"
            profile.mkdir()
            disk_header = (
                "Filesystem 1024-blocks Used Available Capacity iused ifree "
                "%iused Mounted on\n"
            )
            (profile / "sample.disk-before.txt").write_text(
                disk_header + "/dev/disk 1000 400 600 40% 1 2 0% /nix\n",
                encoding="utf-8",
            )
            (profile / "sample.disk-after.txt").write_text(
                disk_header + "/dev/disk 1000 450 550 45% 1 2 0% /nix\n",
                encoding="utf-8",
            )
            before_memory = """2026-08-09T00:00:00-07:00
Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free: 100.
Pages active: 200.
Pageins: 5.
vm.swapusage: total = 2.00G used = 512.00M free = 1.50G
System-wide memory free percentage: 25%
"""
            after_memory = """2026-08-09T00:01:00-07:00
Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free: 90.
Pages active: 210.
Pageins: 7.
vm.swapusage: total = 2.00G used = 576.00M free = 1.44G
System-wide memory free percentage: 20%
"""
            (profile / "sample.memory-before.txt").write_text(
                before_memory, encoding="utf-8"
            )
            (profile / "sample.memory-after.txt").write_text(
                after_memory, encoding="utf-8"
            )
            output = root / "system-state.tsv"
            result = run_tool(
                "summarize-system-state.py",
                "--root",
                str(root),
                "--output",
                str(output),
                "--summary-output",
                str(root / "system-state-summary.tsv"),
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            with output.open(newline="", encoding="utf-8") as stream:
                rows = {
                    row["metric"]: float(row["delta"])
                    for row in csv.DictReader(stream, delimiter="\t")
                }
            self.assertEqual(rows["filesystem_available_bytes"], -50 * 1024)
            self.assertEqual(rows["vm_pages_free_bytes"], -10 * 16384)
            self.assertEqual(rows["vm_pageins"], 2)
            self.assertEqual(rows["swap_used_bytes"], 64 * 1024**2)
            self.assertEqual(rows["memory_free_percent"], -5)


if __name__ == "__main__":
    unittest.main()
