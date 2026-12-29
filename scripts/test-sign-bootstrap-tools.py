"""Verify Intel signatures with Darwin after building through step 08b."""

import hashlib
import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


TARGET = pathlib.Path(os.environ.get("TARGET", ROOT / "target"))


class SigningTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = pathlib.Path(self.temp.name)
        self.tool = self.directory / "hex1"
        subprocess.run(
            [
                str(ROOT / "seed/hex0-amd64-darwin"),
                str(ROOT / "sources/hex1_AMD64_darwin.hex0"),
                str(self.tool),
            ],
            check=True,
        )
        with self.tool.open("r+b") as output:
            output.truncate(0x1000000)
        self.tool.chmod(0o755)

    def sign(self, *tools, enabled="1"):
        return subprocess.run(
            [
                "/bin/sh",
                str(ROOT / "scripts/sign-bootstrap-tools.sh"),
                *map(str, tools or [self.tool]),
            ],
            env=dict(os.environ, TARGET=str(TARGET), BOOT_SIGN_EXECUTABLES=enabled),
            capture_output=True,
            text=True,
            check=False,
        )

    def test_disabled_preserves_bytes(self):
        before = self.tool.read_bytes()
        self.assertEqual(self.sign(enabled="0").returncode, 0)
        self.assertEqual(self.tool.read_bytes(), before)

    @unittest.skipUnless((TARGET / "bin/macho-sign").is_file(), "requires step 08b")
    def test_signed_image(self):
        before = self.tool.read_bytes()
        inode = self.tool.stat().st_ino
        result = self.sign()
        self.assertEqual(result.returncode, 0, result.stderr)
        subprocess.run(
            ["/usr/bin/codesign", "--verify", "--strict", str(self.tool)], check=True
        )
        data = self.tool.read_bytes()
        # The Intel hex1 template starts its instructions at offset 1024.
        self.assertEqual(data[1024 : len(before)], before[1024:])
        # SuperBlob, CodeDirectory and the fixed-length identifier.
        slot = len(before) + 20 + 88 + 16
        for start in range(0, len(before), 4096):
            self.assertEqual(
                data[slot : slot + 32],
                hashlib.sha256(data[start : start + 4096]).digest(),
            )
            slot += 32
        self.assertNotEqual(self.tool.stat().st_ino, inode)
        source = self.directory / "input.hex1"
        source.write_text("41 42\n")
        output = self.directory / "output"
        subprocess.run([str(self.tool), str(source), str(output)], check=True)
        self.assertEqual(output.read_bytes(), b"AB")
        signed = self.tool.read_bytes()
        inode = self.tool.stat().st_ino
        # An installed image must never be signed twice.
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertEqual(self.tool.read_bytes(), signed)
        self.assertEqual(self.tool.stat().st_ino, inode)

    def test_scripts_and_symlinks_are_not_modified(self):
        link = self.directory / "link"
        link.symlink_to(self.tool)
        script = self.directory / "script"
        script.write_text("#!/bin/sh\nexit 0\n")
        script.chmod(0o755)
        before = self.tool.read_bytes()
        self.assertNotEqual(self.sign(link, script).returncode, 0)
        self.assertEqual(self.tool.read_bytes(), before)
        self.assertEqual(script.read_text(), "#!/bin/sh\nexit 0\n")

    @unittest.skipUnless((TARGET / "bin/macho-sign").is_file(), "requires step 08b")
    def test_reject_seed(self):
        # The fixed seed has no signable LINKEDIT layout; callers must keep
        # it untouched rather than silently accepting a failed signature.
        self.tool.write_bytes((ROOT / "seed/hex0-amd64-darwin").read_bytes())
        before = self.tool.read_bytes()
        self.assertNotEqual(self.sign().returncode, 0)
        self.assertEqual(self.tool.read_bytes(), before)
        self.assertEqual(list(self.directory.glob("*.signed.*")), [])


if __name__ == "__main__":
    unittest.main()
