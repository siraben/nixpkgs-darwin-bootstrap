"""Maintainer-only tests of step 44 staging and smoke-test failure handling.

Stub compilation here isolates the shell contract; the real bootstrap smoke
must still run with the chain-built compiler.
"""

import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class WrapperInstallTests(unittest.TestCase):
    def run_step(self, *, compiler_status=0, missing=None):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            target = root / "target with spaces"
            tools = target / "bin"
            tools.mkdir(parents=True)
            for name in [
                "macho-sign",
                "tcc-boot3",
                "elf64-to-m1",
                "m1-to-hex2",
                "hex2",
                "boot-ar",
                "m1-split",
                "select-members",
                "ctor-table",
                "macho-layout",
            ]:
                if name == missing:
                    continue
                tool = tools / name
                tool.write_text("#!/bin/sh\nexit 0\n")
                tool.chmod(0o755)
            (target / "work/tinycc-tools").mkdir(parents=True)
            for file in ("libc.o", "libc.M1"):
                (target / "work/tinycc-tools" / file).touch()
            sources = root / "sources"
            for name in [
                "tcc-darwin/headers/stdio.h",
                "tcc-darwin/crt1-tcc-sysv.M1",
                "bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1",
                "stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2",
            ]:
                path = sources / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            (sources / "tcc-darwin/tcc-darwin-cc.sh").write_text(
                "#!/bin/sh\n"
                'printf "#!/bin/sh\\nexit 42\\n" > "$3"\n'
                'chmod +x "$3"\n'
                f"exit {compiler_status}\n"
            )
            scripts = root / "scripts"
            scripts.mkdir()
            for name in ["sign-bootstrap-tools.sh", "pad-macho.sh"]:
                shutil.copy(ROOT / "scripts" / name, scripts / name)
            (scripts / "check-tinycc-driver.sh").write_text(
                'set -e\n"$1" hello.c -o hello\n'
                "status=0\n./hello || status=$?\n"
                'test "$status" = 42\necho "exit 42"\n'
            )
            env = dict(
                os.environ,
                ROOT=str(root),
                TARGET=str(target),
                SOURCES=str(sources),
                PATH=f"{tools}:/usr/bin:/bin",
            )
            return subprocess.run(
                ["/bin/sh", str(ROOT / "steps/44-tinycc-darwin-cc.sh")],
                check=False,
                env=env,
                capture_output=True,
                text=True,
            )

    def test_complete_driver_with_spaces_in_prefix(self):
        result = self.run_step()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("exit 42", result.stdout)

    def test_compiler_failure_not_hidden_by_successful_binary(self):
        result = self.run_step(compiler_status=17)
        self.assertEqual(result.returncode, 17, result.stderr)
        self.assertNotIn("exit 42", result.stdout)

    def test_missing_helper_has_no_host_fallback(self):
        result = self.run_step(missing="macho-layout")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing driver tool macho-layout", result.stderr)


if __name__ == "__main__":
    unittest.main()
