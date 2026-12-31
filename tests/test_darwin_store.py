"""Check the store paths selected by the Darwin build graph without starting Nix."""

import runpy
import unittest
from pathlib import Path

SCRIPT = Path(__file__).parents[1] / "scripts/inspect-darwin-stdenv.py"
store_outputs = runpy.run_path(str(SCRIPT))["store_outputs"]


def recipe(outputs, **inputs):
    return {
        "env": {name: "/nix/store/" + path for name, path in outputs.items()},
        "outputs": {name: {"path": path} for name, path in outputs.items()},
        "inputs": {
            "drvs": {key: {"outputs": names, "dynamicOutputs": {}} for key, names in inputs.items()}
        },
    }


class StoreTests(unittest.TestCase):
    def test_follow_only_requested_outputs(self):
        graph = {
            "driver": recipe({"out": "cc"}, clang=["out"], llvm=["dev"]),
            "clang": recipe({"out": "clang"}, llvm=["lib"]),
            "llvm": recipe({"dev": "headers", "lib": "library", "python": "bindings"}),
        }
        paths = store_outputs(graph, {"driver"})
        self.assertEqual({Path(p).name for p in paths}, {"cc", "clang", "headers", "library"})

    def test_shared_source_requires_the_same_fixed_hash_and_method(self):
        graph = {key: recipe({"out": "source"}) for key in ("first", "second")}
        with self.assertRaisesRegex(ValueError, "conflicting producers"):
            store_outputs(graph, graph.keys())
        for drv in graph.values():
            drv["outputs"]["out"] = {"hash": "same", "method": "flat"}
        self.assertEqual(len(store_outputs(graph, graph.keys())), 1)
        graph["second"]["outputs"]["out"]["method"] = "nar"
        with self.assertRaisesRegex(ValueError, "conflicting producers"):
            store_outputs(graph, graph.keys())
