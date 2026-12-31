"""Checks on build inputs. These fixtures never download upstream sources."""

import hashlib
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in ["scripts", "tarballs", "mirror"]:
            (self.root / name).mkdir()
        for name in ["tarball-sha256s.sh", "fetch-sources.sh", "cctools.sh"]:
            shutil.copy(ROOT / "scripts" / name, self.root / "scripts")
        self.manifest = self.root / "scripts/tarballs.txt"
        self.cache = self.root / "tarballs/example.tar.gz"
        self.mirror = self.root / "mirror/example.tar.gz"
        self.digest = hashlib.sha256(b"upstream").hexdigest()
        self.manifest.write_text(f"{self.digest}  https://example.invalid/example.tar.gz\n")
        self.cctools = self.mirror.with_name("cctools-1.tar.gz")
        self.cctools.write_bytes(b"upstream")
        pins = self.root / "nix/darwin-stdenv/sources.txt"
        pins.parent.mkdir(parents=True)
        pins.write_text(
            f"{self.digest}  tar  https://github.com/apple-oss-distributions/cctools/archive/"
            f"{self.cctools.name}\n"
        )

    def shell(self, script, *args):
        return subprocess.run(
            ["/bin/sh", script, *args],
            capture_output=True,
            text=True,
            cwd=self.root,
            env=dict(
                os.environ,
                ROOT=str(self.root),
                TARGET=str(self.root / "target"),
                BOOT_TARBALL_DIR=str(self.mirror.parent),
            ),
            check=False,
        )

    def test_verify_checks_every_pin_and_reports_the_digest(self):
        self.cache.write_bytes(b"upstream")
        result = self.shell("scripts/fetch-sources.sh", "--verify")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(self.cctools.name, result.stderr)
        self.assertEqual(result.stdout, f"{self.digest}  {self.cache.name}\n")
        self.assertFalse(self.cache.with_name(self.cctools.name).exists())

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
        self.assertEqual(self.cache.with_name(self.cctools.name).read_bytes(), b"upstream")

    def test_nyacc_and_make_check_before_extraction(self):
        # Distinguish the stage's verifier from the host mirror check.
        verifier = self.root / "target/bin/boot-sha256"
        verifier.parent.mkdir(parents=True)
        digest = "0" * 64
        verifier.write_text(f"#!/bin/sh\necho {digest}\n")
        verifier.chmod(0o755)
        shutil.copy(ROOT / "scripts/tarballs.txt", self.manifest)
        for step, archive in [
            ("19-nyacc", "nyacc-4.0.0.tar.gz"),
            ("45-gnumake", "make-4.4.1.tar.gz"),
        ]:
            with self.subTest(step=step):
                (self.cache.parent / archive).write_bytes(b"corrupted")
                result = self.shell(ROOT / "steps" / (step + ".sh"))
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"SHA256 mismatch (got {digest}", result.stderr)
                self.assertEqual(list((self.root / "target").iterdir()), [verifier.parent])


class SeedTests(unittest.TestCase):
    def test_commented_sources_describe_both_binaries(self):
        # Independent decoder for review only. Never build with its output.
        for arch, size in [("amd64", 4096), ("aarch64", 34656)]:
            with self.subTest(arch=arch):
                name = f"hex0-{arch}-darwin"
                seed = (ROOT / "seed" / name).read_bytes()
                source = (ROOT / "nix/hex0" / (name + ".hex0")).read_text()
                decoded = bytes.fromhex(
                    " ".join(line.split("#")[0].split(";")[0] for line in source.splitlines())
                )
                self.assertEqual(len(seed), size)
                self.assertEqual(seed, decoded)
                self.assertEqual(
                    hashlib.sha256(seed).hexdigest(),
                    (ROOT / "seed" / (name + ".sha256")).read_text().strip(),
                )

    def test_unpinned_seed_is_rejected_before_execution(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "bin").mkdir()
            name = "hex0-amd64-darwin"
            (root / name).write_text('#!/bin/sh\ntouch "$TARGET/ran"\n')
            shutil.copy(ROOT / "seed" / (name + ".sha256"), root)
            result = subprocess.run(
                ["/bin/sh", ROOT / "steps/01-hex0.sh"],
                capture_output=True,
                text=True,
                env=dict(os.environ, ROOT=str(ROOT), TARGET=tmp, SEED=tmp, SOURCES=tmp),
                check=False,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("SHA-256 mismatch", result.stderr)
            self.assertFalse((root / "ran").exists())
