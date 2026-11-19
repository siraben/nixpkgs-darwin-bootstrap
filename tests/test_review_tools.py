#!/usr/bin/env python3
"""Regression tests for host-side bootstrap review evidence tools."""

from __future__ import annotations

import csv
import hashlib
import importlib.util
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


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
    def test_raw_seed_declares_only_its_platform_runtime_for_sandboxing(self) -> None:
        expression = (ROOT / "nix/stage0-posix/hex0.nix").read_text(encoding="utf-8")
        self.assertIn('seedRuntimeDeps = [ "/usr/lib/libSystem.B.dylib" ];', expression)
        self.assertEqual(expression.count("__impureHostDeps = seedRuntimeDeps;"), 2)
        self.assertIn('builder = root + "/../seed/hex0-amd64-darwin";', expression)
        self.assertIn('builder = root + "/../seed/hex0-aarch64-darwin";', expression)
        self.assertNotIn("__noChroot", expression)

    def test_elf64_to_m1_signs_at_its_declared_linkedit_boundary(self) -> None:
        expression = (
            ROOT / "nix" / "mescc-tools" / "elf64-to-m1.nix"
        ).read_text(encoding="utf-8")
        self.assertIn('linkeditOffset="$((0x1000000))"', expression)
        self.assertIn('truncate -s "$linkeditOffset" elf64-to-m1', expression)
        self.assertNotIn("/usr/bin/truncate", expression)
        self.assertIn("source ${darwin.signingUtils}", expression)
        self.assertIn("sign elf64-to-m1", expression)
        self.assertNotIn("0x800000 + 0x2000000", expression)

    def test_gcc_orchestration_declares_only_named_host_file_tools(self) -> None:
        profile = (ROOT / "nix/scripts/darwin/orchestration-host-deps.nix").read_text()
        for tool in ("/bin/cp", "/bin/chmod", "/bin/mkdir", "/bin/rm", "/bin/ln",
                     "/usr/bin/readlink", "/usr/bin/mktemp", "/usr/bin/codesign"):
            self.assertIn('"' + tool + '"', profile)
        for forbidden in ('(subpath', '"/usr/bin"', '"/usr/bin/cc"',
                          '"/usr/bin/clang"', '"/Users"'):
            self.assertNotIn(forbidden, profile)
        for name in ("gcc-4.6/all-gcc.nix", "gcc-4.6/bootstrap.nix", "gcc-4.6/libgcc.nix",
                     "gcc-4.6/cxx.nix", "gcc-10/default.nix", "gcc-latest/default.nix",
                     "gcc-latest/strict.nix"):
            expression = (ROOT / "nix" / name).read_text()
            self.assertIn("__impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;",
                          expression, name)
            self.assertNotIn("__noChroot", expression)
            self.assertNotIn("sandboxProfile =", expression)

    def test_bootstrap_formatter_and_chain_selftest_cover_zero_padding(self) -> None:
        library = (ROOT / "nix/bootstrap/tinycc-sysv-libc.c").read_text()
        self.assertNotIn("tmp_pos + append_num_raw", library)
        self.assertEqual(library.count("len = tmp_pos;"), 3)
        expression = (ROOT / "nix/tinycc/darwin-cc.nix").read_text()
        self.assertIn('$out/bin/tcc-darwin-cc format.c -o format', expression)
        self.assertIn('cmp format.stdout ${root + "/scripts/tinycc/selftest/format.expected"}', expression)
        expected = (ROOT / "nix/scripts/tinycc/selftest/format.expected").read_text()
        self.assertEqual(expected.splitlines()[0], "00 0c 000c 000C 0014 014 0XC")
        self.assertIn("0x010f10 0X010F10 00000000 00000000\n", expected)
        self.assertNotIn("00x", expected)

    def test_formatter_fixture_covers_gcc_generator_prefix_and_varargs_paths(self) -> None:
        fixture = (ROOT / "nix/scripts/tinycc/selftest/format.c").read_text()
        for fragment in ('%#08x', '0x10f10', 'fprintf(stdout,', 'vfprintf(stdout,',
                         'snprintf(buffer,', '%-#8x', '%08d'):
            self.assertIn(fragment, fixture)
        library = (ROOT / "nix/bootstrap/tinycc-sysv-libc.c").read_text()
        self.assertIn("tmp + prefix, len - prefix", library)
        self.assertIn("alt && value != 0", library)

    def test_coreutils_installed_md5_gate_uses_known_digest_vectors(self) -> None:
        expression = (ROOT / "nix/coreutils/default.nix").read_text()
        self.assertIn('"$out/bin/md5sum" coreutils-md5-empty.input coreutils-md5-abc.input', expression)
        self.assertIn("cmp coreutils-installed-md5.stdout coreutils-installed-md5.expected", expression)
        expected = expression.split("<<'MD5_EXPECTED'\n", 1)[1].split("\nMD5_EXPECTED", 1)[0]
        self.assertEqual(expected.splitlines(), [
            hashlib.md5(b"").hexdigest() + "  coreutils-md5-empty.input",
            hashlib.md5(b"abc").hexdigest() + "  coreutils-md5-abc.input",
        ])

    def test_gcc_entry_scripts_use_the_builders_selected_bash(self) -> None:
        scripts = {
            "gcc-4.6/libgcc.nix": "gcc-4.6/libgcc.sh",
            "gcc-4.6/bootstrap.nix": "gcc-4.6/driver.sh",
            "gcc-4.6/cxx.nix": "gcc-4.6/cxx.sh",
            "gcc-10/default.nix": "gcc-modern/bootstrap-gcc.sh",
            "gcc-latest/default.nix": "gcc-modern/bootstrap-gcc.sh",
            "gcc-latest/strict.nix": "gcc-modern/bootstrap-gcc.sh",
        }
        for expression, script in scripts.items():
            self.assertIn('"$BASH" ${root + "/scripts/' + script + '"}',
                          (ROOT / "nix" / expression).read_text(), expression)
        self.assertNotIn('"/usr/bin/env"',
                         (ROOT / "nix/scripts/darwin/orchestration-host-deps.nix").read_text())

    def test_generated_compiler_scripts_do_not_require_host_env(self) -> None:
        for script in ("gcc-4.6/cxx.sh", "gcc-modern/bootstrap-gcc.sh"):
            # The operator-facing source header may use env. Generated scripts
            # in the remainder must use a pinned Bash or the admitted /bin/sh.
            body = (ROOT / "nix/scripts" / script).read_text().split("\n", 1)[1]
            self.assertNotIn("#!/usr/bin/env", body, script)
        modern = (ROOT / "nix/scripts/gcc-modern/bootstrap-gcc.sh").read_text()
        self.assertEqual(modern.count("\n#!$BASH\n"), 3)
        self.assertIn("<<'FIXINC_SH'\n#!/bin/sh\nexit 0", modern)

    def test_libgcc_wrapper_pins_interpreter_without_changing_body(self) -> None:
        script = (ROOT / "nix/scripts/gcc-4.6/libgcc.sh").read_text()
        copy_body = script.split('if [ -n "$xgcc_wrapper_template" ]; then\n', 1)[1].split("\nfi", 1)[0]
        template = ROOT / "nix/scripts/gcc-4.6/xgcc-wrapper.sh"
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / "work/build/gcc").mkdir(parents=True)
            result = subprocess.run(
                ["bash", "-ec", copy_body + "\nwork/build/gcc/xgcc-bootstrap --version"],
                cwd=work, text=True, capture_output=True,
                env={**os.environ, "xgcc_wrapper_template": str(template),
                     "GCC46_PHASE36_CC1": "/must-not-run",
                     "GCC46_PHASE36_AS": "/must-not-run", "GCC46_PHASE36_VERSION": "4.6.4"},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "xgcc (GCC) 4.6.4\n")
            generated = (work / "work/build/gcc/xgcc-bootstrap").read_text().splitlines()
            self.assertTrue(generated[0].startswith("#!/"))
            self.assertNotIn("/usr/bin/env", generated[0])
            self.assertEqual(generated[1:], template.read_text().splitlines()[1:])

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
                    cwd=work, text=True, capture_output=True,
                    env={**os.environ, "GCC46_PHASE36_CC1": str(compiler),
                         "GCC46_PHASE36_AS": "/must-not-run", "GCC46_PHASE36_VERSION": "4.6.4"},
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                arguments = result.stdout.splitlines()
                self.assertEqual(arguments.count("-nostdinc"), 1)
                self.assertEqual(arguments[arguments.index("-isystem") + 1], str(headers))
                self.assertIn(str(source), arguments)

    def test_direct_cxx_wrapper_pins_interpreter_and_keeps_chain_driver(self) -> None:
        script = (ROOT / "nix/scripts/gcc-4.6/cxx.sh").read_text()
        function = script.split("write_direct_cxx_wrapper() {", 1)[1].split(
            "\nwrite_deployment_target_wrapper() {", 1)[0]
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / "gcc").mkdir()
            driver = work / "gcc/xgcc"
            driver.write_text("#!/bin/sh\nprintf 'chain-xgcc\\n'\n")
            driver.chmod(0o755)
            result = subprocess.run(
                ["bash", "-ec", "write_direct_cxx_wrapper() {" + function +
                 "\nwrite_direct_cxx_wrapper\n./gcc/cxx-bootstrap --version"],
                cwd=work, text=True, capture_output=True,
                env={**os.environ, "GCC46_BOOTSTRAP_AS": "/must-not-run"},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "chain-xgcc\n")
            header = (work / "gcc/cxx-bootstrap").read_text().splitlines()[0]
            self.assertTrue(header.startswith("#!/"), header)
            self.assertNotIn("/usr/bin/env", header)
            self.assertNotIn("__DARWIN_BOOTSTRAP_BASH__", header)

    def test_modern_input_wrapper_pins_interpreter_and_keeps_chain_compiler(self) -> None:
        script = (ROOT / "nix/scripts/gcc-modern/bootstrap-gcc.sh").read_text()
        function = script.split("write_input_compiler_wrapper() {", 1)[1].split(
            "\nwrite_input_compiler_wrapper gcc", 1)[0]
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            driver = work / "chain-compiler"
            driver.write_text("#!/bin/sh\nprintf 'chain-compiler\\n'\n")
            driver.chmod(0o755)
            result = subprocess.run(
                ["bash", "-ec", "write_input_compiler_wrapper() {" + function +
                 '\ninput_wrapper_dir="$PWD"\nwrite_input_compiler_wrapper gcc ' +
                 '"$PWD/chain-compiler" /must-not-run\n./gcc --version'],
                cwd=work, text=True, capture_output=True,
                env={**os.environ, "GCC_MODERN_INPUT_HOST_SHORTCUTS": "0",
                     "GCC_MODERN_INPUT_HOST_LINK_SHORTCUTS": "0"},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "chain-compiler\n")
            header = (work / "gcc").read_text().splitlines()[0]
            self.assertTrue(header.startswith("#!/"), header)
            self.assertNotIn("/usr/bin/env", header)

    def test_gcc46_all_gcc_normalizes_unsigned_build_tool_execution(self) -> None:
        expression = (
            ROOT / "nix" / "gcc-4.6" / "all-gcc.nix"
        ).read_text(encoding="utf-8")
        helper = (
            ROOT / "nix" / "scripts" / "darwin" / "prepare-signed-build-tools.sh"
        ).read_text(encoding="utf-8")
        self.assertIn("prepare-signed-build-tools.sh", expression)
        self.assertIn("export CODESIGN_ALLOCATE=${cctools}/bin/codesign_allocate", expression)
        self.assertIn('export CONFIG_SHELL="$DARWIN_SIGNED_BUILD_TOOLS/bash"', expression)
        self.assertIn(
            'export CC="$DARWIN_SIGNED_BUILD_TOOLS/bash $DARWIN_SIGNED_BUILD_TOOLS/tcc-darwin-cc"',
            expression,
        )
        for pinned_tool in (
            "${darwin.sigtool}/bin/codesign",
            "${darwin.sigtool}/bin/sigtool",
            "${cctools}/bin/codesign_allocate",
        ):
            self.assertIn(pinned_tool, expression)
        self.assertIn("prepare_signed_cctools ${cctools} ${darwin.sigtool}", expression)
        self.assertIn('export RANLIB="$DARWIN_SIGNED_CCTOOLS/ranlib"', expression)
        for requirement in (
            "/bin/cp -L",
            "/usr/bin/codesign --force --sign - --timestamp=none",
            "/usr/bin/codesign --verify --strict",
        ):
            self.assertIn(requirement, helper)

    def test_retained_all_gcc_configs_use_persistent_signed_tool_paths(self) -> None:
        expression = (ROOT / "nix/gcc-4.6/all-gcc.nix").read_text()
        assignment = 'export DARWIN_SIGNED_BUILD_TOOLS="$out/share/darwin-bootstrap/signed-build-tools"'
        self.assertIn(assignment, expression)
        self.assertLess(expression.index(assignment), expression.index('source ${root + "/scripts/darwin/prepare-signed-build-tools.sh"}'))

    def test_signed_tool_directory_accepts_persistent_override_and_keeps_default(self) -> None:
        helper = (ROOT / "nix/scripts/darwin/prepare-signed-build-tools.sh").read_text()
        setup = "DARWIN_SIGNED_BUILD_TOOLS=" + helper.split("\nDARWIN_SIGNED_BUILD_TOOLS=", 1)[1].split("\n# These are", 1)[0]
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory).resolve()
            for selected in (None, work / "output/signed-build-tools"):
                env = dict(os.environ)
                env.pop("DARWIN_SIGNED_BUILD_TOOLS", None)
                if selected is not None:
                    env["DARWIN_SIGNED_BUILD_TOOLS"] = str(selected)
                result = subprocess.run(
                    ["bash", "-ec", setup + '\nprintf "%s\\n" "$DARWIN_SIGNED_BUILD_TOOLS"'],
                    cwd=work, env=env, capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                expected = selected or work / ".darwin-signed-build-tools"
                self.assertEqual(result.stdout.strip(), str(expected))
                self.assertTrue(expected.is_dir())

    def test_signed_multicall_tools_keep_original_basenames_and_siblings(self) -> None:
        helper = (ROOT / "nix/scripts/darwin/prepare-signed-build-tools.sh").read_text()
        expression = (ROOT / "nix/gcc-4.6/all-gcc.nix").read_text()
        self.assertIn('DARWIN_SIGNED_CCTOOLS="$DARWIN_SIGNED_BUILD_TOOLS/cctools"', helper)
        self.assertIn('ar nm ranlib strip lipo otool codesign_allocate', helper)
        self.assertIn('prepare_signed_build_tool "cctools/$cctools_tool_name"', helper)
        self.assertIn('for signing_tool_name in codesign sigtool;', helper)
        self.assertIn('prepare_signed_build_tool "signing/$signing_tool_name"', helper)
        self.assertIn('export CODESIGN_ALLOCATE="$DARWIN_SIGNED_CCTOOLS/codesign_allocate"', helper)
        self.assertIn('export PATH="$DARWIN_SIGNED_CCTOOLS:$DARWIN_SIGNED_BUILD_TOOLS:$PATH"', expression)
        for variable, tool in (("AR", "ar"), ("NM", "nm"), ("RANLIB", "ranlib"),
                               ("STRIP", "strip"), ("LIPO", "lipo"), ("OTOOL", "otool")):
            self.assertIn(f'export {variable}="$DARWIN_SIGNED_CCTOOLS/{tool}"', expression)
        self.assertNotIn("cctools-ranlib", expression)
        self.assertNotIn("tinycc-codesign", expression)

    def test_gcc46_overlay_uses_signed_platform_file_tools(self) -> None:
        script = (
            ROOT / "nix" / "scripts" / "gcc-4.6" / "driver.sh"
        ).read_text(encoding="utf-8")
        wrapper = script.split('cat > "$out/bin/gcc" <<EOF_GCC', 1)[1]
        for invocation in (
            "/bin/ln -s",
            "/bin/mkdir -p",
            "/bin/cp",
            "/bin/rm",
            "/usr/bin/readlink",
            "/usr/bin/mktemp",
        ):
            self.assertIn(invocation, wrapper)
        self.assertNotRegex(wrapper, r"(?m)^\s+ln -s ")

    def test_gcc46_provenance_archive_returns_to_work_root(self) -> None:
        script = (
            ROOT / "nix" / "scripts" / "gcc-4.6" / "cxx.sh"
        ).read_text(encoding="utf-8")
        self.assertIn("work_root=$PWD", script)
        archive = script.split(
            'provenance_archive="$bootstrap_share/work-regular-files.tar.gz"',
            1,
        )[1]
        self.assertIn('(\n  cd "$work_root"\n  LC_ALL=C find src/gcc build/gcc', archive)

    def test_gcc46_provenance_parses_grouped_default_object(self) -> None:
        script = ROOT / "scripts" / "collect-gcc46-provenance.py"
        spec = importlib.util.spec_from_file_location("gcc46_provenance", script)
        self.assertIsNotNone(spec)
        self.assertIsNotNone(spec.loader)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as directory:
            consumer = Path(directory)
            share = consumer / "share" / "darwin-bootstrap"
            share.mkdir(parents=True)
            (share / "make.log").write_text(
                "(SHLIB_LINK='dummy'; \\\n"
                "/usr/bin/true -c \\\n"
                "  ../../src/gcc/cp/g++spec.c)\n",
                encoding="utf-8",
            )
            compiled, links, rows = module.compile_and_link_evidence(consumer)
        self.assertIn("g++spec.o", compiled)
        self.assertEqual(links, [])
        self.assertEqual(rows[0]["source_paths"], "../../src/gcc/cp/g++spec.c")

    def test_observed_redline_workers_are_background_noise(self) -> None:
        command = r'''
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
'''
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
            "time-gcc46-reuse-ab.sh",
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
    fields = [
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
                    ["2026-08-09T00:00:00-07:00", 10, 1, 10.0, 1024, "/usr/libexec/fseventsd"],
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


class PairedSummaryTests(unittest.TestCase):
    fields = ["pair", "order", "stage", "exit_code", "elapsed_seconds"]

    def test_balanced_complete_pairs_are_accepted(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            samples = root / "samples.tsv"
            write_tsv(
                samples,
                self.fields,
                [
                    [1, 1, "reuse", 0, 10.0],
                    [1, 2, "no-reuse", 0, 20.0],
                    [2, 1, "no-reuse", 0, 18.0],
                    [2, 2, "reuse", 0, 12.0],
                ],
            )
            summary = root / "summary.tsv"
            result = run_tool(
                "summarize-ab.py",
                "--input",
                str(samples),
                "--pairs-output",
                str(root / "pairs.tsv"),
                "--summary-output",
                str(summary),
                "--expected-pairs",
                "2",
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            with summary.open(newline="", encoding="utf-8") as stream:
                row = next(csv.DictReader(stream, delimiter="\t"))
            self.assertEqual(row["accepted_pairs"], "2")
            self.assertEqual(row["reuse_first_pairs"], "1")
            self.assertEqual(row["no_reuse_first_pairs"], "1")
            self.assertEqual(row["positive_pairs_reuse_faster"], "2")
            self.assertEqual(row["two_sided_exact_sign_test_p"], "0.500000000")

    def test_noncontiguous_pair_ids_are_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            samples = root / "samples.tsv"
            write_tsv(
                samples,
                self.fields,
                [
                    [1, 1, "reuse", 0, 10.0],
                    [1, 2, "no-reuse", 0, 20.0],
                    [3, 1, "no-reuse", 0, 18.0],
                    [3, 2, "reuse", 0, 12.0],
                ],
            )
            result = run_tool(
                "summarize-ab.py",
                "--input",
                str(samples),
                "--pairs-output",
                str(root / "pairs.tsv"),
                "--summary-output",
                str(root / "summary.tsv"),
                "--expected-pairs",
                "2",
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("accepted pair ids are [1, 3]", result.stderr)


if __name__ == "__main__":
    unittest.main()
