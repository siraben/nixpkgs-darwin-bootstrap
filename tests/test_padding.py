"""Padding must preserve all input bytes, even at the file size limit."""

import subprocess
import tempfile
import unittest
from pathlib import Path

PAD = Path(__file__).resolve().parents[1] / "scripts/pad-macho.sh"


class PaddingTests(unittest.TestCase):
    def test_padding(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "some image"
            for size, success, result in [
                ("4", False, b"hello"),
                ("5", True, b"hello"),
                ("9", True, b"hello" + bytes(4)),
                ("", False, b"hello"),
                ("-1", False, b"hello"),
            ]:
                with self.subTest(size=size):
                    binary.write_bytes(b"hello")
                    run = subprocess.run(
                        ["/bin/sh", PAD, binary, size], capture_output=True, check=False
                    )
                    self.assertEqual(run.returncode == 0, success)
                    self.assertEqual(binary.read_bytes(), result)
