"""Checks on build inputs. These fixtures never download upstream sources."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in ["scripts", "tarballs", "mirror"]:
            (self.root / name).mkdir()
        for name in ["tarball-sha256s.sh", "fetch-sources.sh"]:
            shutil.copy(ROOT / "scripts" / name, self.root / "scripts")
        self.manifest = self.root / "scripts/tarballs.txt"
        self.cache = self.root / "tarballs/example.tar.gz"
        self.mirror = self.root / "mirror/example.tar.gz"
        self.digest = hashlib.sha256(b"upstream").hexdigest()
        self.manifest.write_text(f"{self.digest}  https://example.invalid/example.tar.gz\n")

    def shell(self, script):
        return subprocess.run(
            ["/bin/sh", script], capture_output=True, text=True, cwd=self.root,
            env=dict(os.environ, ROOT=str(self.root), TARGET=str(self.root / "target"),
                     BOOT_TARBALL_DIR=str(self.mirror.parent)),
        )

    def test_verify_checks_every_pin_and_reports_the_digest(self):
        self.cache.write_bytes(b"upstream")
        result = self.shell("scripts/tarball-sha256s.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, f"{self.digest}  {self.cache.name}\n")
        with self.manifest.open("a") as stream:
            stream.write(f"{self.digest}  https://example.invalid/another.tar.gz\n")
        result = self.shell("scripts/tarball-sha256s.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("another.tar.gz", result.stderr)

    def test_empty_and_duplicate_manifests_are_rejected(self):
        self.cache.write_bytes(b"upstream")
        self.manifest.write_text(self.manifest.read_text() * 2)
        self.assertNotEqual(self.shell("scripts/tarball-sha256s.sh").returncode, 0)
        self.manifest.write_text("")
        self.assertNotEqual(self.shell("scripts/tarball-sha256s.sh").returncode, 0)

    def test_bad_mirror_is_never_installed(self):
        self.cache.write_bytes(b"old")
        self.mirror.write_bytes(b"wrong")
        result = self.shell("scripts/fetch-sources.sh")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA256 mismatch", result.stderr)
        self.assertEqual(self.cache.read_bytes(), b"old")
        self.assertEqual(list(self.cache.parent.iterdir()), [self.cache])
        self.mirror.write_bytes(b"upstream")
        result = self.shell("scripts/fetch-sources.sh")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.cache.read_bytes(), b"upstream")

    def test_nyacc_and_make_check_before_extraction(self):
        shutil.copy(ROOT / "scripts/tarballs.txt", self.manifest)
        for step, archive in [("19-nyacc", "nyacc-1.09.1.tar.gz"),
                              ("45-gnumake", "make-4.4.1.tar.gz")]:
            with self.subTest(step=step):
                (self.cache.parent / archive).write_bytes(b"corrupted")
                result = self.shell(ROOT / "steps" / (step + ".sh"))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("SHA256 mismatch", result.stderr)
                self.assertFalse((self.root / "target").exists())
