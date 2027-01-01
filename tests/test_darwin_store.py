"""Check the store paths selected by the Darwin build graph without starting Nix."""

import runpy
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

SCRIPT = Path(__file__).parents[1] / "scripts/inspect-darwin-stdenv.py"
audit = runpy.run_path(str(SCRIPT))
store_outputs = audit["store_outputs"]


def recipe(outputs, **inputs):
    return {
        "env": {name: "/nix/store/" + path for name, path in outputs.items()},
        "outputs": {name: {"path": path} for name, path in outputs.items()},
        "inputs": {
            "drvs": {key: {"outputs": names, "dynamicOutputs": {}} for key, names in inputs.items()}
        },
    }


class StoreTests(unittest.TestCase):
    def test_renaming_a_bootstrap_download_does_not_hide_it(self):
        stock = {"tools": recipe({}, a=["out"], b=["out"]) | {"name": "bootstrap-tools"}}
        for key in ("a", "b"):
            stock[key] = {
                "name": key,
                "env": {"url": f"https://example.org/{key}"},
                "outputs": {"out": {"hash": key}},
            }
        renamed = recipe({"out": "renamed"}) | {"name": "renamed"}
        renamed["structuredAttrs"] = {"urls": ["https://mirror/a", "https://example.org/a"]}
        with self.assertRaisesRegex(ValueError, "stock bootstrap URL"):
            audit["reject_stock_downloads"](stock, {"other": renamed})
        renamed["structuredAttrs"]["urls"].pop()
        renamed["outputs"]["out"]["hash"] = "b"
        with self.assertRaisesRegex(ValueError, "stock bootstrap hash"):
            audit["reject_stock_downloads"](stock, {"other": renamed})

    def test_universal_binary_cannot_pass_as_a_program_or_a_java_class(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "program"
            path.write_bytes(bytes.fromhex("cafebabe 00000002"))
            with self.assertRaisesRegex(ValueError, "unexpected file header"):
                audit["check_images"](path.parent, "X86_64", [path])
            inspect = audit["inspect_toolchain"]
            with patch.dict(inspect.__globals__, requisites=lambda root: {root}):
                with self.assertRaisesRegex(ValueError, "unexpected link input"):
                    inspect(directory, None, "X86_64", None)
                probe = path.parent / "share/gettext/javaversion.class"
                probe.parent.mkdir(parents=True)
                path.rename(probe)
                with self.assertRaisesRegex(ValueError, "unexpected Java class"):
                    inspect(directory, None, "X86_64", None)

    def test_every_archive_member_except_the_index_needs_an_object_header(self):
        count = audit["count_objects"]
        archive = "lib.a\n- a.o\nMach header\nMH_MAGIC_64 ARM64 ALL 0x00 OBJECT\n"
        self.assertEqual(count("lib.a", archive, "ARM64"), 1)
        indexed = archive.replace("- a.o", "- __.SYMDEF\n- a.o")
        self.assertEqual(count("lib.a", indexed, "ARM64"), 1)
        sorted_index = indexed.replace("__.SYMDEF", "__.SYMDEF SORTED")
        self.assertEqual(count("lib.a", sorted_index, "ARM64"), 1)
        with self.assertRaisesRegex(ValueError, "bad object"):
            count("lib.a", sorted_index, "X86_64")
        with self.assertRaisesRegex(ValueError, "missing object headers"):
            count("lib.a", indexed.replace("__.SYMDEF", "bitcode.o"), "ARM64")

    def test_sdk_metadata_requires_a_matching_header(self):
        inspect = audit["inspect_sdk"]
        with TemporaryDirectory() as directory:
            sdk = Path(directory).resolve()
            (sdk / "stdio.h").write_bytes(b"/* header */\n")
            data = sdk / "notes.bitstream"
            with patch.dict(inspect.__globals__, requisites=lambda path: {path}):
                data.write_bytes(b"RMRK\0")
                self.assertEqual(inspect(sdk), {"text": 1, ".bitstream": 1})
                for contents in (b"!<arch>\n", audit["MH_MAGIC_64"], b"BC\xc0\xde", b"data\0"):
                    data.write_bytes(contents)
                    with self.assertRaisesRegex(ValueError, "unexpected binary in SDK"):
                        inspect(sdk)

    def test_distinguish_install_names_from_imports_and_search_paths(self):
        headers = """Load command 0
          cmd LC_ID_DYLIB
         name tee (offset 24)
Load command 1
          cmd LC_LOAD_WEAK_DYLIB
         name /usr/lib/libc++.1.dylib (offset 24)
Load command 2
          cmd LC_RPATH
         path @executable_path/../lib (offset 12)
"""
        inspect = audit["check_load_paths"]
        self.assertEqual(inspect(headers, set())["libraries"], ["/usr/lib/libc++.1.dylib"])
        for changed in (
            headers.replace("LC_ID_DYLIB", "LC_REEXPORT_DYLIB"),
            headers.replace("/usr/lib/", "/usr/local/lib/"),
            headers.replace("@executable_path/../lib", "/opt/lib"),
        ):
            with self.assertRaisesRegex(ValueError, "unexpected LC_"):
                inspect(changed, set())

    def test_source_review_includes_link_inputs_without_execute_permission(self):
        with TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            (root / "loop").symlink_to(root)
            (root / "configure").write_text("#!/bin/sh\n")
            (root / "configure").chmod(0o755)
            for name in ("example", "launcher.exe", "data"):
                (root / name).write_bytes(b"example\0")
            (root / "example").chmod(0o755)
            (root / "library").write_bytes(b"!<arch>\n")
            (root / "object").write_bytes(audit["MH_MAGIC_64"])
            (root / "module").write_bytes(b"BC\xc0\xde")
            files = list(audit["binary_candidates"](root))
            self.assertCountEqual(
                [(Path(f["path"]).name, f["executable"], f["kind"]) for f in files],
                [
                    ("example", True, "other"),
                    ("launcher.exe", False, "other"),
                    ("library", False, "archive"),
                    ("object", False, "Mach-O"),
                    ("module", False, "LLVM bitcode"),
                ],
            )
            (root / "outside").symlink_to(root.parent)
            with self.assertRaisesRegex(ValueError, "outside the closure"):
                list(audit["binary_candidates"](root))

    def test_two_fetchers_can_share_an_archive_before_curl_exists(self):
        graph = {
            "early": recipe({"out": "hello.tar.gz"}),
            "later": recipe({"out": "hello.tar.gz"}, curl=["dev"]),
            "curl": recipe({"out": "program", "dev": "headers"}),
        }
        for key, drv in graph.items():
            drv["builder"] = "builtin:fetchurl" if key == "early" else "bash"
        graph["later"]["structuredAttrs"] = {"urls": ["mirror://gnu/hello.tar.gz"]}
        for key in ("early", "later"):
            graph[key]["outputs"]["out"] = {"hash": "pinned", "method": "flat"}
        downloads = audit["checkpoint_roots"](graph, {}, "downloads")
        self.assertEqual(downloads, {"early", "later"})
        self.assertEqual(list(audit["requested_inputs"](graph, downloads)), [("curl", "dev")])
        self.assertEqual(
            list(store_outputs(graph, downloads, downloads_only=True)), ["/nix/store/hello.tar.gz"]
        )
        self.assertIn("/nix/store/headers", store_outputs(graph, {"later"}))
        # The recipe that needs curl must survive either store hash order.
        graph["other"] = graph.pop("early")
        paths = store_outputs(graph, {"later", "other"})
        self.assertEqual(paths["/nix/store/hello.tar.gz"][0], "later")

    def test_prepared_sources_need_a_builder_and_a_fixed_hash(self):
        graph = {
            "raw": recipe({"out": "archive"}),
            "tar": recipe({"out": "tar"}),
            "tree": recipe({"out": "source"}, raw=["out"], tar=["out"]),
            "compiler": recipe({"out": "cc"}, tree=["out"]),
        }
        for key in ("raw", "tree"):
            graph[key]["outputs"]["out"]["hash"] = "pinned"
        self.assertEqual(audit["checkpoint_roots"](graph, {}, "prepared"), {"tree"})

    def test_hello_allows_a_new_store_location_but_keeps_the_build_flags(self):
        def build(prefix, check):
            bash = recipe({"out": prefix + "-bash"})
            bash["name"] = "bash"
            hello = recipe({"out": prefix + "-hello"}, shell=["out"])
            hello.update(name="hello", builder=bash["env"]["out"] + "/bin/bash")
            hello["env"]["doCheck"] = check
            return audit["hello_recipe"]({"hello": hello, "shell": bash}, "hello")

        self.assertEqual(build("stock", "1"), build("seed", "1"))
        self.assertNotEqual(build("stock", "1"), build("seed", ""))

    def test_each_timed_client_must_use_the_selected_stdenv(self):
        timed = audit["timed_inputs"]
        with self.assertRaisesRegex(ValueError, "--timing"):
            timed({}, {"checkpoints": {}}, "plan")
        plan = {
            "selected": {},
            "experiment": [{"name": "stdenv-darwin", "drvPath": "final"}],
            "checkpoints": {
                "seed-darwin-stdenv": "final",
                "seed-darwin-check": "test",
                "seed-darwin-hello": "hello",
            },
        }
        env = {"final": recipe({"out": "cc", "dev": "headers"})}
        clients = {name: recipe({"out": name}, final=["out"]) for name in ("test", "hello")}
        with patch.dict(timed.__globals__, derivations=lambda *args: {k: clients[k] for k in args}):
            _, roots = timed(env, plan, "seed-darwin-hello")
            self.assertEqual(roots, {"hello"})
            graph, roots = timed(env, plan, "plan")
            self.assertEqual(roots, {"final", "test", "hello"})
            paths = store_outputs(graph, roots)
            self.assertEqual({Path(p).name for p in paths}, {"cc", "headers", "test", "hello"})
            clients["test"] = recipe({"out": "test"}, stock=["out"])
            for choice in ("seed-darwin-check", "plan"):
                with self.assertRaisesRegex(ValueError, "seed-darwin-check bypasses"):
                    timed(env, plan, choice)
        plan["checkpoints"]["other"] = "unrelated"
        with self.assertRaisesRegex(ValueError, "outside"):
            timed(env, plan, "other")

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
