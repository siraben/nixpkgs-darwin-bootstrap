"""Regression checks for committed-source release layout and provenance."""

import json
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class SourcePackageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.repo = self.directory / "repo"
        self.repo.mkdir()
        self.git("init", "-q")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "commit.gpgsign", "false")
        (self.repo / "nix").mkdir()
        (self.repo / "nix/source.hex0").write_text("41 42\n")
        (self.repo / "sources").mkdir()
        (self.repo / "sources/input.hex0").symlink_to("../nix/source.hex0")
        (self.repo / "build.sh").write_text("#!/bin/sh\nexit 0\n")
        (self.repo / "build.sh").chmod(0o755)
        self.commit()

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.repo), *args], stderr=subprocess.PIPE)

    def commit(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "fixture")

    def export(self, name="source.tar.gz"):
        output = self.directory / name
        result = subprocess.run(
            [
                "python3",
                str(ROOT / "scripts/package-source.py"),
                "--repo",
                str(self.repo),
                "--output",
                str(output),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        return output, result

    def test_committed_files_links_modes_and_revision(self):
        (self.repo / ".pi").mkdir()
        (self.repo / ".pi/private.log").write_text("not for release\n")
        (self.repo / "smoke").write_bytes(b"local binary")
        (self.repo / "nix/source.hex0").write_text("dirty edit\n")
        output, result = self.export()
        self.assertEqual(result.returncode, 0, result.stderr)
        metadata = json.loads(Path(str(output) + ".json").read_text())
        self.assertEqual(metadata["revision"], self.git("rev-parse", "HEAD").decode().strip())
        self.assertEqual(metadata["symlinks"], 1)
        prefix = metadata["prefix"]
        with tarfile.open(output) as archive:
            names = archive.getnames()
            self.assertFalse(any(".pi" in name or "smoke" in name for name in names))
            link = archive.getmember(prefix + "sources/input.hex0")
            self.assertTrue(link.issym())
            self.assertEqual(link.linkname, "../nix/source.hex0")
            self.assertEqual(archive.getmember(prefix + "build.sh").mode & 0o777, 0o755)
            self.assertEqual(archive.extractfile(prefix + "nix/source.hex0").read(), b"41 42\n")
            # Extraction restores the shell-facing alias, unlike the old tarballs.
            extracted = self.directory / "extracted"
            archive.extractall(extracted, filter="data")
            self.assertEqual((extracted / prefix / "sources/input.hex0").read_bytes(), b"41 42\n")

    def test_repeatable_and_refuses_overwrite(self):
        first, result = self.export()
        self.assertEqual(result.returncode, 0, result.stderr)
        second, result = self.export("second.tar.gz")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(first.read_bytes(), second.read_bytes())
        original = first.read_bytes()
        _, result = self.export()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(first.read_bytes(), original)

    def test_rejects_lfs_pointer_before_publication(self):
        (self.repo / "nix/source.hex0").write_text(
            "version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 1\n"
        )
        self.commit()
        output, result = self.export()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Git LFS pointer", result.stderr)
        self.assertFalse(output.exists())

    def test_rejects_escaping_or_missing_symlink_target(self):
        for target in ["../../outside", "../nix/missing.hex0"]:
            with self.subTest(target=target):
                link = self.repo / "sources/input.hex0"
                link.unlink()
                link.symlink_to(target)
                self.commit()
                output, result = self.export()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("symlink", result.stderr)
                self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
