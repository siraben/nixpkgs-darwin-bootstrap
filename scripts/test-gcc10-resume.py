"""Maintainer-only tests for the GCC 10 resume tool's environment contract."""

import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class ResumeTests(unittest.TestCase):
    def check_resume(self, custom_target):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / "scripts").mkdir()
            for name in ["gcc-elf-tools.sh", "gcc10-env.sh", "gcc10-resume-make.sh"]:
                shutil.copy(ROOT / "scripts" / name, root / "scripts" / name)
            target = root / ("scratch target" if custom_target else "target")
            build = target / "work/gcc10-all-gcc/build"
            libcpp = build / "build-x86_64-apple-darwin/libcpp"
            libcpp.mkdir(parents=True)
            makefile = libcpp / "Makefile"
            makefile.write_text("AR = ar\n")
            (target / "bin").mkdir()
            make = target / "bin/make"
            make.write_text(
                '#!/bin/sh\npwd > cwd.txt\nenv > env.txt\nprintf "%s\\n" "$@" > args.txt\nexit 23\n'
            )
            make.chmod(0o755)
            compiler = target / "bin/tcc-darwin-cc"
            compiler.touch(mode=0o755)
            cxx = target / "gcc46-cxx/bin/g++"
            cxx.parent.mkdir(parents=True)
            cxx.touch(mode=0o755)
            env = {"PATH": "/usr/bin:/bin"}
            if custom_target:
                env["TARGET"] = str(target)
            result = subprocess.run(
                ["/bin/sh", str(root / "scripts/gcc10-resume-make.sh")],
                env=env,
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 23, result.stderr)
            self.assertEqual(
                pathlib.Path((build / "cwd.txt").read_text().strip()).resolve(),
                build.resolve(),
            )
            actual = dict(
                line.split("=", 1) for line in (build / "env.txt").read_text().splitlines()
            )
            for variable, driver in (("CC", compiler), ("CXX", cxx)):
                for name in (variable, variable + "_FOR_BUILD"):
                    self.assertEqual(actual[name], driver.name)
                    self.assertEqual(shutil.which(actual[name], path=actual["PATH"]), str(driver))
            for name in ("AS", "LD", "NM", "STRIP", "DSYMUTIL", "LIPO", "OTOOL"):
                self.assertEqual(actual[name], "false")
            self.assertNotIn("-fpermissive", actual["CXXFLAGS"].split())
            self.assertEqual(actual["AR_FOR_BUILD"], str(target / "bin/boot-ar"))
            self.assertEqual(
                actual["TCC_DARWIN_CACHE_DIR"],
                str(target / "work/.tcc-darwin-archive-cache"),
            )
            self.assertEqual(actual["GCC10_BUILD"], str(build))
            self.assertEqual(actual["MACOSX_DEPLOYMENT_TARGET"], "10.6")
            arguments = (build / "args.txt").read_text().splitlines()
            self.assertEqual(arguments[:3], ["all-gcc", "-j1", "MAKEINFO=true"])
            self.assertIn("CXXFLAGS=" + actual["CXXFLAGS"], arguments)
            # The top makefile resets MAKEOVERRIDES. Only the actual words
            # forwarded to gcc/ can disable specs and header regeneration.
            [targets] = [arg.split("=", 1)[1] for arg in arguments if arg.startswith("TARGET-gcc=")]
            self.assertEqual(
                targets.split(),
                ["cc1", "xgcc", "libgcc-support", "GCC_PASSES=xgcc", "STMP_FIXINC="],
            )
            self.assertEqual(makefile.read_text(), "AR = ar\n")
            self.assertFalse((build / "gcc/gcov-tool").exists())

    def test_default_target(self):
        self.check_resume(False)

    def test_custom_target_with_spaces(self):
        self.check_resume(True)


if __name__ == "__main__":
    unittest.main()
