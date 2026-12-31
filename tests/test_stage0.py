"""Negative controls for the standalone graph auditor."""

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("stage0", ROOT / "scripts/audit-stage0.py")
stage0 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage0)


class InputTests(unittest.TestCase):
    def test_source_tree(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "inputs"
            root.mkdir()
            (root / "cc.c").write_text("int main() {return 0;}\n")
            (root / "link").symlink_to("cc.c")
            self.assertEqual(stage0.text_tree(root), 1)
            (root / "blob").write_bytes(b"\x7fELF\0")
            with self.assertRaisesRegex(ValueError, "binary input"):
                stage0.text_tree(root)
            (root / "blob").unlink()
            (Path(tmp) / "outside").write_text("unexpected")
            (root / "other").symlink_to("../outside")
            with self.assertRaises(ValueError):
                stage0.text_tree(root)


class GraphTests(unittest.TestCase):
    def setUp(self):
        self.drv = "0" * 32 + "-hex0-raw.drv"
        self.node = {
            "env": {"name": "hex0-raw"},
            "inputs": {"drvs": {}, "srcs": []},
        }
        self.graph = {"derivations": {self.drv: self.node}}

    def rejected(self, reason):
        with self.assertRaisesRegex(ValueError, reason):
            stage0.audit(self.graph, stage0.STORE / self.drv, "x86_64-darwin")

    def test_bootstrap_tools_edge(self):
        tools = "1" * 32 + "-bootstrap-tools.drv"
        self.graph["derivations"][tools] = {"env": {"name": "bootstrap-tools"}}
        self.node["inputs"]["drvs"][tools] = {}
        self.rejected("depends on.*bootstrap-tools")

    def test_injected_host_tool(self):
        self.node["env"]["__impureHostDeps"] = "/usr/bin/cc"
        self.rejected("unexpected host paths")

    def test_archiver_before_mes(self):
        tools = "1" * 32 + "-darwin-stage0-tools.drv"
        self.graph["derivations"] = {
            tools: {
                "env": {"name": "darwin-stage0-tools", "__impureHostDeps": "/usr/bin/tar"},
                "inputs": {"drvs": {self.drv: {}}},
            },
            self.drv: self.node,
        }
        self.rejected("darwin-stage0-tools unexpected host paths")

    def test_sandbox_escape(self):
        self.node["env"]["__noChroot"] = "1"
        self.rejected("uses __noChroot")
