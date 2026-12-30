#!/usr/bin/env python3
"""Inspect the full Intel build plan without starting a builder."""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def nix(*args):
    flags = ["--offline", "--option", "allow-import-from-derivation", "false"]
    return json.loads(subprocess.check_output(["nix", *args, *flags], cwd=ROOT))


def graph(stages):
    result = nix("derivation", "show", "--recursive", stages[0]["drvPath"])
    return {Path(key).name: drv for key, drv in result["derivations"].items()}


def check(ok, message):
    if not ok:
        raise ValueError(message)


def inputs(drv):
    return {Path(key).name for key in drv["inputs"]["drvs"]}


def closure(graph, root):
    pending = [Path(root).name]
    seen = set()
    while pending:
        node = pending.pop()
        if node not in seen:
            seen.add(node)
            pending.extend(inputs(graph[node]))
    return seen


def fixed_outputs(graph):
    # The same input can occur in several stages with different builders.
    return {
        (d["env"]["out"], out["hash"], out["method"])
        for d in graph.values()
        if "hash" in (out := d["outputs"].get("out", {}))
    }


def compare(plan, stock, experiment):
    baseline = fixed_outputs(stock)
    current = fixed_outputs(experiment)
    removed = {path for path, _, _ in baseline - current}
    consumers = {
        d["name"]
        for d in stock.values()
        if any(stock[k]["env"].get("out") in removed for k in inputs(d))
    }
    expected = {
        "bootstrap-tools",
        "apple-sdk-14.4",
        "libcxx-21.1.6+apple-sdk-26.4",
        "cpio-2.15",
        "pbzx-1.0.2",
        "patchutils-0.3.3",
        "patchutils-0.4.2",
    }
    check(consumers == expected, f"changed source consumers: {sorted(consumers ^ expected)}")
    check(len(removed) == 11, "review the list of replaced sources")

    before = plan["stock"]
    after = plan["experiment"]
    names = [s["name"] for s in before]
    check(names == [s["name"] for s in after], "the sequence of Darwin stages changed")
    check(names[-2] == "bootstrap-stage1-stdenv-darwin", "cannot identify the first wrapper")
    chosen = {key: Path(path).name for key, path in plan["selected"].items()}
    wrapper = experiment[Path(after[-2]["compiler"]).name]
    check({chosen["sdk"], chosen["response"]} <= inputs(wrapper), "unexpected wrapper inputs")

    def only(name):
        (key,) = (k for k, d in experiment.items() if d["name"] == name)
        return key

    tools = only("bootstrap-tools")
    check(
        inputs(experiment[tools]) == {only("darwin-seed-unpack"), only("darwin-stage0-cc")},
        "bootstrap files were not replaced",
    )
    out = experiment[tools]["env"]["out"]
    final = experiment[Path(after[0]["drvPath"]).name]
    check(out in final["env"]["disallowedRequisites"].split(), "final output check disappeared")
    check(chosen["libcxx"] in inputs(experiment[only("libcxx-21.1.6+apple-sdk-26.4")]), "C++ SDK")
    references = {}
    boot_urls = {
        stock[key]["env"]["url"]
        for d in stock.values()
        if d["name"] == "bootstrap-tools"
        for key in inputs(d)
    }
    check(len(boot_urls) == 2, "expected two stock bootstrap downloads")
    fetched = set()
    headers_seen = 0
    for d in experiment.values():
        name = d["name"]
        if name == "apple-sdk-14.4":
            check(chosen["raw"] in inputs(d), "a later SDK has another source")
            headers_seen += 1
        check(name not in {"unpack", "bootstrap-tools.tar.xz"}, "stock bootstrap input")
        attrs = d.get("structuredAttrs", d["env"])
        if d["builder"] == "builtin:fetchurl":
            check(attrs["url"] not in boot_urls, "stock download with a different name")
            fetched.add((attrs["url"], attrs["outputHash"]))
        elif "hash" in d["outputs"].get("out", {}):
            check(not attrs.get("urls") and not attrs.get("url"), f"external fetcher for {name}")
        # A link can be created even if its target is missing. Keep the
        # native tools visible until a build verifies these paths.
        command = attrs.get("buildCommand", "")
        paths = re.findall(re.escape(out) + r"/([a-zA-Z0-9._+*/-]+)", command)
        if paths:
            found = {path.rstrip("/") for path in paths} - {"bin", "include"}
            references[name] = sorted(set(references.get(name, [])) | found)

    check(headers_seen == 5, "review the later SDK consumers")
    manifest = ROOT / "nix/darwin-stdenv/sources.txt"
    for line in manifest.read_text().splitlines():
        digest, _, url = line.split()
        check((url, digest) in fetched, f"unused or changed raw input: {url}")
    check(not removed & {path for path, _, _ in current}, "changed pin under an old store path")
    return {
        "stages": {
            name: {
                "stock": len(closure(stock, old["drvPath"])),
                "experiment": len(closure(experiment, new["drvPath"])),
            }
            for name, old, new in reversed(list(zip(names, before, after, strict=True)))
        },
        "unchangedFixedOutputs": len(baseline & current),
        "removedFixedOutputs": sorted(removed),
        "nativePathsToVerify": references,
        "validation": "Evaluation only. The first compiler wrapper still requires bin/clang.",
    }


if __name__ == "__main__":
    try:
        plan = nix("eval", "--json", "--no-write-lock-file", ".#lib.darwinSeedStages")
        result = compare(plan, graph(plan["stock"]), graph(plan["experiment"]))
        print(json.dumps(result, indent=2))
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Darwin stdenv comparison failed: {exc}")
