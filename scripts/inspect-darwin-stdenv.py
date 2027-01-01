#!/usr/bin/env python3
"""Compare Darwin build plans and optionally check an installed toolchain."""

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
STORE = Path("/nix/store")
MH_MAGIC_64 = (0xFEEDFACF).to_bytes(4, "little")
AR_MAGIC = b"!<arch>\n"
# gettext-1.0/gettext-tools/gnulib-lib/javaversion.class
GETTEXT_JAVA_VERSION = "sha256-K+4msLdhpSpBimSI2Uvor4JKMKP4f1DLjTX0t6VKE6Y="


def nix(*args):
    flags = ["--offline", "--option", "allow-import-from-derivation", "false"]
    return json.loads(subprocess.check_output(["nix", *args, *flags], cwd=ROOT))


def derivations(*roots):
    result = nix("derivation", "show", "--recursive", *roots)
    return {Path(key).name: drv for key, drv in result["derivations"].items()}


def check(ok, message):
    if not ok:
        raise ValueError(message)


def seed_plan(system, timing, packages=()):
    """Match the timer's frozen derivations before following any store paths."""
    tag = ""
    expected = {}
    if timing:
        settings = (timing / "hardware.txt").read_text().splitlines()
        check(f"system={system}" in settings, f"timing run is for another system: {timing}")
        tags = [s.removeprefix("seed_tag=") for s in settings if s.startswith("seed_tag=")]
        if tags or "mode=fresh" in settings:
            check(
                len(tags) == 1 and re.fullmatch(r"timing-[0-9]+-[0-9]+", tags[0]),
                "invalid timing tag",
            )
            tag = tags[0]
        for row in (timing / "plan.tsv").read_text().splitlines():
            name, path = row.split("\t")
            check(re.fullmatch(r"[a-zA-Z0-9_+.-]+", name), "invalid checkpoint name")
            check(name not in expected, f"duplicate checkpoint: {name}")
            expected[name] = path
        check("seed-stage1-check" in expected, "timing plan lacks the stage 1 check")

    # Select the client and the build plan with the same seed tag. Accept
    # attribute paths such as darwin.sigtool, never arbitrary Nix expressions.
    attrs = []
    for name in sorted(set(packages or ())):
        parts = name.split(".")
        check(all(re.fullmatch(r"[a-zA-Z0-9_+-]+", p) for p in parts), f"invalid package: {name}")
        path = ".".join(map(json.dumps, parts))
        attrs.append(f'"{name}" = pkgs.{path}.drvPath;')
    names = " ".join(map(json.dumps, expected))
    select = f"""
        lib: let
          pkgs = lib.darwinPackagesWithTag "{system}" "{tag}";
          plan = lib.darwinSeedPlan "{system}" "{tag}" [ {names} ];
        in plan // {{ packages = {{ {" ".join(attrs)} }}; }}
    """
    plan = nix("eval", "--json", "--no-write-lock-file", ".#lib", "--apply", select)
    for name, path in expected.items():
        check(plan["checkpoints"][name] == path, f"timing plan differs at {name}")
    if "seed-darwin-hello" in expected:
        check(expected["seed-darwin-hello"] == plan["hello"]["experiment"], "wrong Hello client")
    return plan


def inputs(drv):
    return {Path(key).name for key in drv["inputs"]["drvs"]}


def requested_inputs(graph, keys):
    for key in keys:
        for dependency, request in graph[key]["inputs"]["drvs"].items():
            check(not request["dynamicOutputs"], f"unexpected dynamic input to {key}")
            for name in request["outputs"]:
                yield Path(dependency).name, name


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


def final_requisites(graph, stages):
    """Identify allowed outputs by the first stage that needs them."""
    final = graph[Path(stages[0]["drvPath"]).name]["env"]
    pending = set(final["allowedRequisites"].split())
    found = {}
    # Two builds of Clang have the same name. Keep the stage and the
    # output (out, lib, dev, ...) when comparing their different paths.
    for stage in reversed(stages):
        for key in closure(graph, stage["drvPath"]):
            drv = graph[key]
            for output in drv["outputs"]:
                path = drv["env"].get(output)
                if path in pending:
                    found[path] = (stage["name"], drv["name"], output)
                    pending.remove(path)
    # The setup hooks are source files. They can match byte for byte.
    for path in pending:
        found[path] = ("source", path, "")
    return found


def requisites(root):
    return set(
        subprocess.check_output(
            ["nix-store", "--query", "--requisites", root], text=True
        ).splitlines()
    )


def inspect_final(graph, stages):
    """Check the installed closure, including symlinks to individual seed tools."""
    root = graph[Path(stages[0]["drvPath"]).name]["env"]["out"]
    compiler = graph[Path(stages[0]["compiler"]).name]["env"]["out"]
    paths = requisites(root)
    check({root, compiler} <= paths, "final stdenv or compiler is missing")
    unexpected = paths - {root} - final_requisites(graph, stages).keys()
    check(not unexpected, f"unexpected paths in final stdenv: {sorted(unexpected)}")
    return {"stdenv": root, "compiler": compiler, "paths": len(paths)}


def check_builders(stock, graph, chosen, system):
    bash = "bash-5.3p20" if system == "aarch64-darwin" else "bash-5.3p9"
    # The early C graph has a separate host allowlist in audit-darwin-seed.
    # No later builder should need those extra programs.
    early = set().union(*(closure(graph, chosen[k]) for k in ("bundle", "unpack", "libcxx")))
    host_paths = set()
    builders = set()
    files = set()
    local_network = Counter()
    for key in graph.keys() - early:
        d = graph[key]
        name = d["name"]
        attrs = d.get("structuredAttrs", d["env"])
        deps = attrs.get("__impureHostDeps", [])
        host_paths.update(deps.split() if isinstance(deps, str) else deps)
        check(not attrs.get("__noChroot") and not attrs.get("__impure"), f"impure build: {name}")
        check(not attrs.get("__sandboxProfile"), f"extra sandbox rules for {name}")
        if attrs.get("__darwinAllowLocalNetworking"):
            local_network[name] += 1
        files.update(d["inputs"]["srcs"])
        if d["builder"] == "builtin:fetchurl":
            check(d["system"] == "builtin" and not deps, f"unexpected fetcher for {name}")
            continue

        # A path ending in bin/bash is insufficient. It must come from
        # a direct input built by the seed or one of the Darwin stages.
        shells = {
            graph[i]["env"]["out"] + "/bin/bash"
            for i in inputs(d)
            if graph[i]["name"] in ("bootstrap-tools", "darwin-seed-bootstrap-unpack", bash)
        }
        check(d["system"] == system and d["builder"] in shells, f"builder for {name}")
        builders.add(d["builder"])

    allowed = {
        "/bin/sh",
        "/usr/lib/libSystem.B.dylib",
        "/usr/lib/system/libunc.dylib",
        "/dev/zero",
        "/dev/random",
        "/dev/urandom",
    }
    check(host_paths <= allowed, f"additional host paths: {sorted(host_paths - allowed)}")
    # The stdenv builds OpenSSL twice. The final Hello fetcher adds
    # curl and its own OpenSSL. Match the pinned Nixpkgs in both cases.
    original = Counter(
        d["name"]
        for d in stock.values()
        if d.get("structuredAttrs", d["env"]).get("__darwinAllowLocalNetworking")
    )
    check(local_network == original, f"local network permissions changed: {local_network}")

    # Files copied straight into the store have no builder. Walking
    # derivation edges alone would miss a prebuilt tool supplied this way.
    for source in files:
        path = STORE / source
        check(
            path.parent == STORE
            and not path.is_symlink()
            and path.is_file()
            and "\0" not in path.read_text(encoding="utf-8"),
            f"expected a text input: {path}",
        )
    return {
        "shells": sorted(builders),
        "declaredHostPaths": sorted(host_paths),
        "localNetwork": dict(sorted(local_network.items())),
        "directTextInputs": len(files),
    }


def hello_recipe(graph, root):
    """Compare the build command, flags and source files across two store layouts."""
    drv = graph[root]
    check(list(drv["outputs"]) == ["out"], "unexpected GNU Hello outputs")
    # The store names of Bash, stdenv, the version hook and Hello itself
    # depend on the seed. Keep package names and requested output names.
    deps = list(requested_inputs(graph, [root]))
    command = {key: value for key, value in drv.items() if key not in ("inputs", "outputs")}
    text = json.dumps(command, sort_keys=True)
    for key, name in [*deps, (root, "out")]:
        package = graph[key]
        text = text.replace(package["env"][name], f"<{package['name']}^{name}>")
    return text


def compare_hello(plan, stock, experiment, system):
    """Check the extra recipes needed by the unmodified Nixpkgs client."""

    def split(graph, variant):
        root = Path(plan["hello"][variant]).name
        stdenv = Path(plan[variant][0]["drvPath"]).name
        check(stdenv in inputs(graph[root]), f"{variant} Hello bypasses the final stdenv")
        base = closure(graph, stdenv)
        # Include inputs already built for the stdenv. The stock build
        # downloads libxcrypt earlier than the seed build does.
        extra = closure(graph, root) - base
        sources = fixed_outputs({i: graph[i] for k in extra for i in inputs(graph[k])})
        builds = []
        for key in extra:
            drv = graph[key]
            if "hash" in drv["outputs"].get("out", {}):
                continue
            deps = [(graph[k]["name"], name) for k, name in requested_inputs(graph, [key])]
            builds.append((drv["name"], sorted(deps), sorted(drv["inputs"]["srcs"])))
        return hello_recipe(graph, root), sorted(builds), sources

    original, expected, sources = split(stock, "stock")
    recipe, packages, downloads = split(experiment, "experiment")
    check(original == recipe, "GNU Hello recipe differs from stock Nixpkgs")
    check(packages == expected, "different build inputs for the final GNU Hello")
    check(sources == downloads, "unexpected GNU Hello sources")
    chosen = {key: Path(path).name for key, path in plan["selected"].items()}
    builders = check_builders(stock, experiment, chosen, system)
    return {
        "additionalBuilds": len(packages),
        "fixedInputs": len(downloads),
        "localNetworkIncludingStdenv": builders["localNetwork"],
    }


def check_source_pins(graph, plan, system):
    """The final stdenv exports sigtool even when it never runs it."""
    keys = closure(graph, plan["experiment"][0]["drvPath"]) | closure(graph, plan["sigtool"])
    fetched = set()
    for key in keys:
        drv = graph[key]
        if drv["builder"] == "builtin:fetchurl":
            attrs = drv.get("structuredAttrs", drv["env"])
            fetched.add((attrs["url"], attrs["outputHash"]))
    platform = "arm64" if system == "aarch64-darwin" else "intel"
    for manifest in ("sources.txt", f"{platform}-sources.txt"):
        for line in (ROOT / "nix/darwin-stdenv" / manifest).read_text().splitlines():
            digest, _, url = line.split()
            check((url, digest) in fetched, f"unused or changed raw input: {url}")


def reject_stock_downloads(stock, graph):
    """Changing a download's name or using a mirror must not hide either stock file."""
    files = [
        stock[key] for d in stock.values() if d["name"] == "bootstrap-tools" for key in inputs(d)
    ]
    urls = {d["env"]["url"] for d in files}
    hashes = {d["outputs"]["out"]["hash"] for d in files}
    check(len(urls) == len(hashes) == 2, "expected two stock bootstrap downloads")
    for d in graph.values():
        name = d["name"]
        check(name not in {"unpack", "bootstrap-tools.tar.xz"}, "stock bootstrap input")
        for output in d["outputs"].values():
            check(output.get("hash") not in hashes, f"stock bootstrap hash: {name}")
        attrs = d.get("structuredAttrs", d["env"])
        mirrors = attrs.get("urls") or []
        if isinstance(mirrors, str):
            mirrors = mirrors.split()
        check(urls.isdisjoint([attrs.get("url"), *mirrors]), f"stock bootstrap URL: {name}")


def inspect_packages(plan, stock, stdenv):
    """Follow each client separately. A second package can mask a missing seed."""
    graph = derivations(*plan["packages"].values())
    reject_stock_downloads(stock, graph)
    seed = {Path(plan["selected"][key]).name for key in ("unpack", "bundle")}
    final = Path(plan["experiment"][0]["drvPath"]).name
    extra = graph.keys() - stdenv.keys()
    for key in extra:
        name = graph[key]["name"]
        if name == "bootstrap-tools" or name.endswith("stdenv-darwin"):
            check(seed <= closure(graph, key), f"another bootstrap in {key}")
    fixed = {key for key in extra if any("hash" in o for o in graph[key]["outputs"].values())}
    report = {}
    for attr, drv in plan["packages"].items():
        deps = closure(graph, drv)
        check(seed <= deps, f"{attr} does not use both seed inputs")
        report[attr] = {
            "derivation": drv,
            "recipes": len(deps),
            "reachesFinalStdenv": final in deps,
            "additionalFixedOutputs": sorted(deps & fixed),
        }
    return report


def compare(plan, stock, experiment, system="x86_64-darwin"):
    arm = system == "aarch64-darwin"
    arch = "arm64" if arm else "x86_64"
    libcxx = "libcxx-22.1.6+apple-sdk-27.0" if arm else "libcxx-21.1.6+apple-sdk-26.4"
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
        libcxx,
        "cpio-2.15",
        "libxcrypt-4.5.2",
        "pbzx-1.0.2",
        "patchutils-0.3.3",
        "patchutils-0.4.2",
    }
    check(consumers == expected, f"changed source consumers: {sorted(consumers ^ expected)}")
    check(len(removed) == 12, "review the list of replaced sources")

    before = plan["stock"]
    after = plan["experiment"]
    names = [s["name"] for s in before]
    check(names == [s["name"] for s in after], "the sequence of Darwin stages changed")
    check(names[-2] == "bootstrap-stage1-stdenv-darwin", "cannot identify the first wrapper")
    upstream = Counter(final_requisites(stock, before).values())
    allowed = Counter(final_requisites(experiment, after).values())
    check(
        upstream == allowed, f"changed final requisites: {upstream - allowed}, {allowed - upstream}"
    )
    first_use = Counter(stage for stage, _, _ in allowed.elements())
    # The first rebuilt compiler enters at stage 2, after stage-xclang.
    check(not first_use.keys() & set(names[-3:]), "final stdenv permits an early bootstrap output")
    chosen = {key: Path(path).name for key, path in plan["selected"].items()}
    wrapper = experiment[Path(after[-2]["compiler"]).name]
    check({chosen["sdk"], chosen["response"]} <= inputs(wrapper), "unexpected wrapper inputs")

    def only(name):
        (key,) = (k for k, d in experiment.items() if d["name"] == name)
        return key

    # The small C stdenv and the full Clang stdenv both use Nixpkgs'
    # bootstrap-tools derivation. Identify each one by its two inputs.
    early = {only("darwin-seed-unpack"), only("darwin-stage0-cc")}
    native = {chosen["unpack"], chosen["bundle"]}
    payloads = {k: inputs(d) for k, d in experiment.items() if d["name"] == "bootstrap-tools"}
    check(len(payloads) == 2, "expected the TinyCC and Clang bootstrap tools")
    check(early in payloads.values() and native in payloads.values(), "unexpected bootstrap files")
    tools = next(k for k, deps in payloads.items() if deps == native)
    check(tools in closure(experiment, after[-2]["compiler"]), "wrapper bypasses seed Clang")
    check(tools in inputs(experiment[chosen["response"]]), "response helper bypasses seed Clang")
    # Both compilers are in the Arm build graph. Check which executables
    # and runtime libraries the payload actually installs.
    bundle = experiment[chosen["bundle"]]
    suffix = "-arm64" if arm else ""
    programs = {
        "llvm": only(f"darwin-seed-llvm{suffix}-21.1.8"),
        "signer": only(f"darwin-seed-sigtool{suffix}"),
        "tools": only(f"darwin-seed-tools-{arch}"),
        "runtimes": only("darwin-seed-runtimes-21.1.8"),
        "compilerRT": only("darwin-seed-compiler-rt-21.1.8"),
    }
    for field, key in programs.items():
        check(key in inputs(bundle), f"missing input for {field}")
        check(bundle["env"][field] == experiment[key]["env"]["out"], f"wrong payload for {field}")

    # Follow the file tools' links. The SDK belongs to the build, and a
    # reference to it through one of the programs would keep it installed.
    files = experiment[programs["tools"]]["env"]
    utilities = set(files["inputs"].split())
    unpack = experiment[chosen["unpack"]]["env"]
    check(
        set(unpack["allowedRequisites"].split()) == {files["out"], *utilities},
        "unexpected runtime dependencies allowed for the unpacker",
    )
    payload = {bundle["env"][field] for field in programs}
    check(
        set(bundle["env"]["allowedRequisites"].split()) == utilities | payload | {"out"},
        "unexpected runtime dependencies allowed for the bootstrap tools",
    )

    for key in (*native, programs["runtimes"], programs["compilerRT"]):
        check(experiment[key]["env"]["arch"] == arch, f"unexpected target for {key}")
    out = experiment[tools]["env"]["out"]
    signing = only("signing-utils")
    hook = experiment[signing]["env"]
    check(hook["codesignAllocate"] == out + "/bin/codesign_allocate", "unexpected allocator")
    for name in ("remove-references-to", "nuke-refs"):
        check(signing in inputs(experiment[only(name)]), f"{name} can invalidate signatures")
    final = experiment[Path(after[0]["drvPath"]).name]
    check(out in final["env"]["disallowedRequisites"].split(), "final output check disappeared")
    check(chosen["libcxx"] in inputs(experiment[only(libcxx)]), "C++ SDK")
    references = {}
    reject_stock_downloads(stock, experiment)
    headers_seen = 0
    for d in experiment.values():
        name = d["name"]
        attrs = d.get("structuredAttrs", d["env"])
        if name == "apple-sdk-14.4":
            check(chosen["raw"] in inputs(d), "a later SDK has another source")
            check(
                attrs.get("preInstall", "").count("-remove-binaries.sh") == 1,
                "each SDK should remove compiled code once",
            )
            headers_seen += 1
        output = d["outputs"].get("out", {})
        if d["builder"] == "builtin:fetchurl":
            check(
                attrs["url"].startswith("https://")
                and output["method"] == "flat"
                and output["hash"].startswith("sha256-")
                and not attrs.get("executable"),
                f"expected a pinned source download: {name}",
            )
        elif "hash" in output:
            check(not attrs.get("urls") and not attrs.get("url"), f"external fetcher for {name}")
        # A link can be created even if its target is missing. Keep the
        # native tools visible until a build verifies these paths.
        command = attrs.get("buildCommand", "")
        paths = re.findall(re.escape(out) + r"/([a-zA-Z0-9._+*/-]+)", command)
        if paths:
            found = {path.rstrip("/") for path in paths} - {"bin", "include"}
            references.setdefault(name, set()).update(found)

    check(headers_seen == 5, "review the later SDK consumers")
    check(not removed & {path for path, _, _ in current}, "changed pin under an old store path")
    return {
        "stages": {
            name: {
                "stock": len(closure(stock, old["drvPath"])),
                "experiment": len(closure(experiment, new["drvPath"])),
            }
            for name, old, new in reversed(list(zip(names, before, after, strict=True)))
        },
        "system": system,
        "allowedRequisitesByFirstUse": dict(sorted(first_use.items())),
        "downstream": check_builders(stock, experiment, chosen, system),
        "unchangedFixedOutputs": len(baseline & current),
        "removedFixedOutputs": sorted(removed),
        "nativePaths": {name: sorted(paths) for name, paths in sorted(references.items())},
        "validation": "Evaluation only. Building the stages also tests the installed tools.",
    }


def file_hash(path):
    """Flat source hashes cover the file, without its Nix archive header."""
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return "sha256-" + base64.b64encode(digest.digest()).decode()


def store_outputs(graph, roots, *, downloads_only=False):
    """Follow each build input down to the requested output, such as lib or dev."""
    # The timer builds every output of each selected step with drv^*.
    wanted = {(key, name) for key in roots for name in graph[key]["outputs"]}
    if not downloads_only:
        builds = set().union(*(closure(graph, root) for root in roots))
        wanted.update(requested_inputs(graph, builds))

    paths = {}
    for key, name in sorted(wanted):
        drv = graph[key]
        path = drv["env"][name]
        output = drv["outputs"][name]
        if "hash" not in output:
            check(str(STORE / output["path"]) == path, f"unexpected output path for {key}^{name}")
        if path in paths:
            check(
                "hash" in output and paths[path][1] == output, f"conflicting producers for {path}"
            )
            # Both Hello recipes fetch the same archive. Keep the recipe
            # that needs curl so a cache hit cannot hide an untested fetcher.
            if not inputs(drv):
                continue
        paths[path] = key, output
    return paths


def checkpoint_roots(graph, plan, checkpoint):
    if checkpoint == "downloads":
        # The final Hello recipe uses the ordinary Nixpkgs fetcher.
        # Check its pinned bytes before building curl or its compiler.
        downloads = set()
        for key, drv in graph.items():
            attrs = drv.get("structuredAttrs", drv["env"])
            if drv["builder"] == "builtin:fetchurl" or (
                "hash" in drv["outputs"].get("out", {}) and (attrs.get("url") or attrs.get("urls"))
            ):
                downloads.add(key)
        check(downloads, "no source downloads found")
        return downloads
    if checkpoint == "prepared":
        # These fixed outputs require other derivations to unpack an
        # archive, select SDK headers or turn a commit into a patch.
        sources = {
            key
            for key, drv in graph.items()
            if "hash" in drv["outputs"].get("out", {}) and inputs(drv)
        }
        check(sources, "no prepared sources found")
        return sources
    selected = plan["selected"]
    if checkpoint == "bundle":
        return {Path(selected[name]).name for name in ("bundle", "unpack")}
    if checkpoint == "llvm":
        bundle = graph[Path(selected["bundle"]).name]
        compiler = bundle["env"]["llvm"]
        (key,) = (k for k in inputs(bundle) if graph[k]["env"]["out"] == compiler)
        return {key}
    name = "stdenv-darwin" if checkpoint == "final" else f"bootstrap-{checkpoint}-stdenv-darwin"
    for stage in plan["experiment"]:
        if stage["name"] == name:
            return {Path(stage["drvPath"]).name}
    raise ValueError(f"unknown checkpoint {checkpoint!r}. Use --timing for a named build step")


def timed_inputs(graph, plan, checkpoint):
    """The timing plan has already been matched against the flake."""
    steps = plan["checkpoints"]
    names = steps if checkpoint == "plan" else [checkpoint]
    check(names, "use --timing with --verify-store plan")
    roots = {name: Path(steps[name]).name for name in names}
    # Test programs consume a stdenv. They are absent from its inputs.
    clients = {
        "seed-stage1-check": "stage1",
        "seed-stage1-hello": "stage1",
        "seed-stage2-check": "stage2",
        "seed-darwin-check": "final",
        "seed-darwin-hello": "final",
    }
    for name, root in roots.items():
        if name not in clients:
            check(root in graph, f"{name} is outside the Darwin bootstrap")
    tests = [name for name in names if name in clients]
    if tests:
        graph = graph | derivations(*(steps[name] for name in tests))
    for name in tests:
        expected = checkpoint_roots(graph, plan, clients[name])
        check(expected <= inputs(graph[roots[name]]), f"{name} bypasses its Darwin stdenv")
    return graph, set(roots.values())


def link_input(header):
    """A linker can read a file even when it has no execute bit."""
    if header.startswith((AR_MAGIC, b"!<thin>\n")):
        return "archive"
    if header.startswith((b"BC\xc0\xde", b"\xde\xc0\x17\x0b")):
        return "LLVM bitcode"
    # Mach-O files and universal binaries have 32- and 64-bit headers
    # in either byte order. Java class files share the first fat magic.
    for order in ("little", "big"):
        magic = int.from_bytes(header[:4], order)
        if magic in (0xFEEDFACE, 0xFEEDFACF):
            return "Mach-O"
        if magic in (0xCAFEBABE, 0xCAFEBABF):
            return "universal or Java"
    return None


def binary_candidates(source):
    """Read each regular file once and check links within this source tree."""
    for path in installed_files({source}):
        with path.open("rb") as f:
            header = f.read(512)
        kind = link_input(header)
        if not kind and b"\0" not in header:
            continue
        # Python packaging tools also ship Windows launcher templates
        # without the Unix execute bit.
        executable = bool(path.stat().st_mode & 0o111)
        if kind or executable or path.suffix.lower() == ".exe":
            yield {"path": str(path), "executable": executable, "kind": kind or "other"}


def verify_store(graph, plan, checkpoint, *, installed=False):
    """Include tools that the installed stdenv no longer references."""
    if checkpoint == "downloads":
        # Include the clients' direct downloads. Keep "prepared" scoped
        # to stdenv. The final Hello fetcher needs the finished compiler.
        clients = [p for p in plan.get("checkpoints", {}).values() if Path(p).name not in graph]
        if clients:
            graph = graph | derivations(*clients)
    if checkpoint == "plan" or checkpoint in plan.get("checkpoints", {}):
        graph, roots = timed_inputs(graph, plan, checkpoint)
    else:
        roots = checkpoint_roots(graph, plan, checkpoint)
    paths = store_outputs(graph, roots, downloads_only=checkpoint == "downloads")
    missing = [p for p in paths if not Path(p).exists()]
    check(not missing, f"missing build outputs ({len(missing)}): {missing[:5]}")
    info = nix("path-info", "--json", "--json-format", "1", *paths)
    fixed = 0
    local = set()
    prepared = 0
    unconfirmed = {}
    for path, (key, output) in paths.items():
        # A builder can create its output directory before Nix registers it.
        record = info.get(path)
        check(record is not None, f"unregistered build output: {path}")
        if "hash" not in output:
            check(record["deriver"] == str(STORE / key), f"wrong builder for {path}")
            check(record["ultimate"], f"no local build recorded for {path}")
            local.add(key)
            continue

        # Two recipes can fetch the same fixed output. Compare its bytes
        # with the selected recipe even if Nix recorded another producer.
        if output["method"] == "flat":
            actual = file_hash(path)
        else:
            check(output["method"] == "nar", f"unknown hash method for {path}")
            actual = record["narHash"]
        check(actual == output["hash"], f"fixed output differs: {path}")
        fixed += 1
        if checkpoint != "downloads" and inputs(graph[key]):
            # A cache hit can leave our unpacker or patch filter untested.
            prepared += 1
            requested = str(STORE / key)
            if record.get("deriver") != requested or not record["ultimate"]:
                unconfirmed[path] = {
                    "requested": requested,
                    "recorded": record.get("deriver"),
                    "local": record["ultimate"],
                }

    # Recompute the archive hashes that the local database reports.
    subprocess.run(
        ["nix", "store", "verify", "--offline", "--option", "substitute", "false", *paths],
        check=True,
    )
    result = {
        "through": checkpoint,
        "localBuilds": len(local),
        "localOutputs": len(paths) - fixed,
        "fixedOutputs": fixed,
        "preparedSources": prepared,
        "sourceBuildsToCheck": unconfirmed,
    }
    if checkpoint == "downloads":
        # A cached archive can satisfy two fetchers. List the exact tools
        # the later one would use, so they can be built without refetching.
        result["fetcherInputs"] = sorted(
            {f"{STORE / key}^{name}" for key, name in requested_inputs(graph, roots)}
        )
    if checkpoint == "prepared":
        # Only inspect the source outputs here. Their builders have
        # executable outputs of their own.
        sources = {Path(graph[k]["env"]["out"]) for k in roots}
        result["binaryCandidates"] = sorted(
            (item for source in sources for item in binary_candidates(source)),
            key=lambda item: item["path"],
        )
    if installed:
        result["sdks"] = {
            path: inspect_sdk(Path(path))
            for path, (key, _) in paths.items()
            if graph[key]["name"] in ("darwin-seed-apple-sdk-14.4", "apple-sdk-14.4")
        }
        clients = {}
        for name, drv in plan["checkpoints"].items():
            if checkpoint not in ("plan", name):
                continue
            root = Path(drv).name
            if name in ("seed-stage2-check", "seed-darwin-check"):
                clients[name] = inspect_rebuilt(graph, plan["experiment"], root, paths)
            elif name in ("seed-stage1-hello", "seed-darwin-hello"):
                clients[name] = inspect_hello(graph, plan["experiment"], root, name)
        if checkpoint == "plan":
            result["clients"] = clients
        else:
            result.update(clients.get(checkpoint, {}))
    return result


def check_headers(paths, magic):
    # LLVM 21's llvm-otool can show just the host slice of a universal
    # file even with -arch all. Check the outer header ourselves.
    for path in paths:
        with path.open("rb") as f:
            check(f.read(len(magic)) == magic, f"unexpected file header in {path}")


def verify_signatures(images):
    check_headers(images, MH_MAGIC_64)
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", *images], check=True)


def check_objects(file, headers, arch, count):
    objects = [line.split() for line in headers.splitlines() if line.startswith("MH_")]
    check(len(objects) == count > 0, f"missing object headers in {file}")
    for row in objects:
        check(row[:2] == ["MH_MAGIC_64", arch] and row[4:5] == ["OBJECT"], f"bad object in {file}")
    return count


def count_objects(file, section, arch):
    """Match the archive directory to the Mach-O headers that follow it."""
    listing, _, headers = section.partition("\nMach header\n")
    name, *entries = listing.splitlines()
    check(name == str(file), f"unexpected archive name: {name}")
    # Darwin archives can start with a symbol index. Every other
    # member must have a header, including members objdump might skip.
    if entries and entries[0].endswith((" __.SYMDEF", " __.SYMDEF SORTED")):
        entries.pop(0)
    return check_objects(file, headers, arch, len(entries))


def inspect_seed_archives(bundle, tools, lib, archives):
    """Check the libraries selected by Clang and the Darwin wrappers."""
    (resource,) = (lib / "clang").iterdir()
    builtins = Path(bundle["compilerRT"]) / "lib/darwin"
    for name in ("libclang_rt.osx.a", "libclang_rt.profile_osx.a"):
        for directory in (lib, lib / "darwin", resource / "lib/darwin"):
            check((directory / name).samefile(builtins / name), f"unexpected {name} in {directory}")

    check((lib / "libLLVMCore.a").resolve(strict=True) in archives, "missing LLVM archives")
    return check_archives(tools, bundle["arch"].upper(), archives)


def check_archives(tools, arch, archives):
    # Ask for all headers at once. An archive may contain both targets
    # even when the compiler itself has the expected architecture.
    check(archives, "no static libraries found")
    check_headers(archives, AR_MAGIC)
    command = [tools / "llvm-objdump", "--macho", "--archive-headers", "--private-header"]
    headers = subprocess.check_output([*command, *archives], text=True)
    sections = headers.split("Archive : ")[1:]
    check(len(sections) == len(archives), "missing archive headers")
    pairs = zip(archives, sections, strict=True)
    objects = sum(count_objects(file, section, arch) for file, section in pairs)
    return {"archives": len(archives), "objects": objects}


def run_client(program, expected, **env):
    """Run without a search path and report which libraries dyld loaded from the store."""
    run = subprocess.run(
        [program],
        env={"PATH": "", "DYLD_PRINT_LIBRARIES": "1", **env},
        capture_output=True,
        text=True,
        check=True,
    )
    check(run.stdout == expected, f"unexpected output from {program}: {run.stdout!r}")
    loaded = {Path(p).resolve(strict=True) for p in run.stderr.split() if p.startswith(f"{STORE}/")}
    client = program.resolve(strict=True)
    check(client in loaded, f"missing dyld trace for {program}")
    return loaded - {client}


def inspect_hello(graph, stages, root, checkpoint):
    """Follow the conversion library from the build plan to the running program."""
    hello = graph[root]
    out = hello["env"]["out"]
    if checkpoint == "seed-stage1-hello":
        # The first SDK does not yet propagate libiconv.
        (iconv,) = (
            graph[k]["env"]["out"]
            for k in inputs(hello)
            if graph[k]["name"].startswith("libiconv-")
        )
    else:
        (iconv,) = (
            path
            for path, (_, name, output) in final_requisites(graph, stages).items()
            if name.startswith("libiconv-") and output == "out"
        )
    check(requisites(out) == {out, iconv}, f"unexpected GNU Hello closure: {out}")
    program = Path(out) / "bin/hello"
    library = (Path(iconv) / "lib/libiconv.2.dylib").resolve(strict=True)
    verify_signatures([program, library])
    loaded = run_client(program, "Hello, world!\n")
    check(library in loaded, f"GNU Hello did not load {library}")
    check(all(p.is_relative_to(iconv) for p in loaded), f"unexpected libraries: {sorted(loaded)}")
    return {"program": str(program), "loadedStoreLibraries": sorted(map(str, loaded))}


def run_answer(tools, answer, expected_references):
    """Check the profile and report which store libraries dyld actually loaded."""
    references = subprocess.check_output(
        ["nix-store", "--query", "--references", answer.parent.parent], text=True
    ).splitlines()
    check(references == expected_references, f"unexpected references in {answer}: {references}")
    with TemporaryDirectory() as directory:
        profile = Path(directory) / "answer.profraw"
        loaded = run_client(answer, "42\n", LLVM_PROFILE_FILE=str(profile))
        report = subprocess.check_output(
            [tools / "llvm-profdata", "show", "--function=main", "--counts", profile], text=True
        )
        lines = {line.strip() for line in report.splitlines()}
        check({"main:", "Function count: 1"} <= lines, f"unexpected profile for {answer}: {report}")

    return loaded


def check_lld(graph, stage, clang, tools, arch):
    """Launch a program linked by LLD. The compiler wrapper normally uses ld64."""
    deps = [graph[k] for k, output in requested_inputs(graph, [stage]) if output == "out"]
    (lld,) = (Path(d["env"]["out"]) / "bin/ld64.lld" for d in deps if d["name"].startswith("lld-"))
    (sdk,) = (Path(d["env"]["out"]) for d in deps if d["name"] == "apple-sdk-14.4")
    sdk /= "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    check_images(tools, arch, [lld])

    # Under Rosetta an Arm image can pass codesign and still fail at launch.
    targets = [arch]
    if arch == "X86_64" and os.uname().machine == "arm64":
        targets.append("ARM64")
    with TemporaryDirectory() as directory:
        probe = Path(directory) / "conftest"
        env = {"PATH": "", "TMPDIR": directory}
        link = [clang / "bin/clang", "-isysroot", sdk, f"--ld-path={lld}", "-nostdlib", "-lSystem"]
        source = Path(directory) / "main.c"
        source.write_text("int main(void) { return 0; }\n")
        # Configure tests reuse one output name. A reader that opened it
        # before the link must still see the previous contents.
        probe.write_bytes(b"previous test\n")
        for target in targets:
            triple = f"{target.lower()}-apple-macos11"
            previous = probe.read_bytes()
            with probe.open("rb") as reader:
                command = [*link, "-target", triple, source, "-o", probe]
                subprocess.run(command, env=env, check=True)
                check(reader.read() == previous, "LLD modified an open file in place")
            check_images(tools, target, [probe])
            subprocess.run([probe], env=env, check=True)
    return targets


def inspect_rebuilt(graph, stages, root, paths):
    """Read the profile with the LLVM that supplied this compiler."""
    client = graph[root]
    # The temporary and full LLVM have the same name and version.
    # Follow the test's stdenv to the wrapper, then Clang and its LLVM.
    (stage,) = (s for s in stages if Path(s["drvPath"]).name in inputs(client))
    wrapper = graph[Path(stage["compiler"]).name]
    cc = wrapper.get("structuredAttrs", wrapper["env"])["cc"]
    clang = graph[paths[cc][0]]
    (llvm,) = (graph[k] for k in inputs(clang) if re.fullmatch(r"llvm-[0-9.]+", graph[k]["name"]))
    check(llvm["env"]["out"] in paths, "LLVM tools outside the verified build")
    tools = Path(llvm["env"]["out"]) / "bin"
    answer = Path(client["env"]["out"]) / "bin/answer"
    stdenv = Path(stage["drvPath"]).name
    arch = "ARM64" if client["system"] == "aarch64-darwin" else "X86_64"
    toolchain = inspect_toolchain(graph[stdenv]["env"]["out"], tools, arch, answer)
    if stage["name"] == "stdenv-darwin":
        toolchain["lldTargets"] = check_lld(graph, stdenv, Path(cc), tools, arch)
    # After stage 1 the Apple stub directs dyld to the system libc++.
    loaded = run_answer(tools, answer, [])
    check(not loaded, f"unexpected store libraries in {answer}: {sorted(loaded)}")
    return {"program": str(answer), "toolchain": toolchain}


def check_target(path, roots):
    target = path.resolve(strict=True)
    check(target in roots or not roots.isdisjoint(target.parents), f"outside the closure: {path}")


def installed_files(roots, *, inside=None):
    """Visit each file once, including helpers outside bin and lib."""
    trees = sorted(roots) if inside is None else [inside]
    for root in trees:
        paths = root.rglob("*") if not root.is_symlink() and root.is_dir() else (root,)
        for path in paths:
            if path.is_symlink():
                check_target(path, roots)
            elif path.is_file():
                yield path


def inspect_sdk(sdk):
    """Check the prepared SDK separately from the tools it links to."""
    roots = set(map(Path, requisites(sdk)))
    metadata = {
        ".swiftdoc": b"\xe2\x9c\xa8\x07",
        ".bitstream": b"RMRK",
        ".plist": b"bplist00",
    }
    counts = Counter()
    for path in installed_files(roots, inside=sdk):
        data = path.read_bytes()
        marker = metadata.get(path.suffix)
        if marker and data.startswith(marker):
            counts[path.suffix] += 1
        else:
            # Headers use several encodings. Even an empty ar archive
            # has a magic string, but it need not contain a zero byte.
            check(not link_input(data) and b"\0" not in data, f"unexpected binary in SDK: {path}")
            counts["text"] += 1
    check(counts["text"], f"no text files in SDK: {sdk}")
    return dict(sorted(counts.items()))


def check_images(tools, arch, images):
    verify_signatures(images)
    headers = subprocess.check_output([tools / "llvm-otool", "-lv", *images], text=True)
    cpus = re.findall(r"^MH_MAGIC_64\s+(\S+)", headers, re.MULTILINE)
    check(cpus == [arch] * len(images), f"expected one {arch} image per file")
    return headers


def check_toolchain_images(tools, arch, images):
    # Verify the object reader and profile reader before running either.
    for program in ("llvm-objdump", "llvm-otool", "llvm-profdata"):
        check((tools / program).resolve(strict=True) in images, f"unchecked tool: {program}")
    return check_images(tools, arch, images)


def check_load_paths(headers, roots):
    """Check the paths dyld can follow, including weak imports and reexports."""
    libraries = set()
    run_paths = set()
    for block in re.split(r"^Load command \d+\n", headers, flags=re.MULTILINE)[1:]:
        command = block.partition("\n")[0].strip().removeprefix("cmd ")
        check(command != "LC_DYLD_ENVIRONMENT", "embedded dyld environment")
        # LC_ID_DYLIB gives a library its own name. A plug-in can have
        # a short name like "tee" without importing a relative path.
        library = command.endswith("_DYLIB") and command != "LC_ID_DYLIB"
        if not library and command not in ("LC_RPATH", "LC_LOAD_DYLINKER"):
            continue
        match = re.search(r"^\s*(?:name|path) (.+) \(offset \d+\)$", block, re.MULTILINE)
        check(match, f"cannot read path in {command}")
        name = match[1]
        if command == "LC_LOAD_DYLINKER":
            check(name == "/usr/lib/dyld", f"unexpected dynamic linker: {name}")
            continue
        if library:
            libraries.add(name)
            if name.startswith(("/usr/lib/", "/System/Library/Frameworks/")):
                check(".." not in Path(name).parts, f"invalid system library: {name}")
                continue
        else:
            run_paths.add(name)
            if name == "@executable_path/../lib":
                continue
        path = Path(name)
        check(path.is_relative_to(STORE), f"unexpected {command}: {name}")
        check_target(path, roots)
    check(libraries, "no library imports found")
    return {"libraries": sorted(libraries), "runPaths": sorted(run_paths)}


def inspect_toolchain(stdenv, tools, arch, answer):
    """Check programs, libraries and other link inputs in the rebuilt stdenv."""
    roots = set(map(Path, requisites(stdenv)))
    images = []
    archives = []
    objects = []
    classes = []
    host = {}
    for path in installed_files(roots):
        if path.suffix == ".a":
            archives.append(path)
            continue
        if path.suffix == ".o":
            objects.append(path)
            continue
        # A Java class starts with the same magic as a universal
        # binary. Gettext installs one Java version probe as data.
        executable = os.access(path, os.X_OK)
        if path.suffix == ".class":
            check(
                not executable
                and path.match("share/gettext/javaversion.class")
                and file_hash(path) == GETTEXT_JAVA_VERSION,
                f"unexpected Java class: {path}",
            )
            classes.append(str(path))
            continue
        with path.open("rb") as f:
            header = f.read(512)
        library = path.suffix in (".dylib", ".so", ".bundle") or ".so." in path.name
        if not library and not executable:
            check(not link_input(header), f"unexpected link input: {path}")
            continue
        if header.startswith(b"#!"):
            command = header.splitlines()[0][2:].split()
            check(command, f"missing interpreter: {path}")
            interpreter = Path(command[0].decode())
            if interpreter.is_relative_to(STORE):
                check_target(interpreter, roots)
            else:
                host[str(path)] = str(interpreter)
        elif header.startswith(MH_MAGIC_64):
            images.append(path)
        else:
            check(b"\0" not in header, f"unexpected binary: {path}")
    headers = check_toolchain_images(tools, arch, [answer, *images])
    # Intel also has loose startup objects such as crt1.o.
    if objects:
        check_headers(objects, MH_MAGIC_64)
        command = [tools / "llvm-objdump", "--macho", "--private-header", *objects]
        check_objects(stdenv, subprocess.check_output(command, text=True), arch, len(objects))
    return {
        "storePaths": len(roots),
        "signedImages": len(images),
        "hostInterpreters": host,
        "javaClasses": sorted(classes),
        "looseObjects": len(objects),
        **check_archives(tools, arch, archives),
        **check_load_paths(headers, roots),
    }


def inspect_installed(bundle, answer):
    """Ask Darwin to check the installed code, outside the build."""
    tools = Path(bundle["out"]) / "bin"
    lib = Path(bundle["out"]) / "lib"
    for name in ("sigtool", "codesign", "codesign_allocate"):
        check(os.access(tools / name, os.X_OK), f"missing signing tool: {name}")
    bash = (tools / "bash").resolve(strict=True)
    runtime_images = set()
    for name in ("libc++.1.dylib", "libunwind.1.dylib"):
        expected = Path(bundle["runtimes"]) / "lib" / name
        check((lib / name).samefile(expected), f"unexpected link to {name}")
        runtime_images.add(expected.resolve(strict=True))

    roots = set(map(Path, requisites(bundle["out"])))
    images = [answer]
    archives = []
    scripts = 0
    for path in sorted(installed_files(roots)):
        if path.suffix == ".a":
            archives.append(path)
            continue
        if not os.access(path, os.X_OK):
            check("\0" not in path.read_text(encoding="utf-8"), f"unexpected binary: {path}")
            continue
        with path.open("rb") as f:
            if f.read(2) == b"#!":
                shell = Path(f.readline().decode().strip())
                check(shell.resolve(strict=True) == bash, f"unexpected interpreter in {path}")
                scripts += 1
            else:
                images.append(path)

    check_toolchain_images(tools, bundle["arch"].upper(), images)

    # Include install names as well as imports. An SDK or system copy of
    # libc++ can otherwise satisfy a reference to the wrong library.
    libraries = set()
    client = set()
    image = ""
    linked = subprocess.check_output([tools / "llvm-otool", "-L", *images], text=True)
    for line in linked.splitlines():
        if not line.startswith("\t"):
            image = line.removesuffix(":")
            continue
        library = line[1:].partition(" (compatibility version")[0]
        # Coreutils loads libstdbuf by path. Its own ID is relative.
        if image.endswith("/libexec/coreutils/libstdbuf.so") and library == "src/libstdbuf.so":
            continue
        if image == str(answer):
            client.add(library)
        libraries.add(library)
    expected = {
        "/usr/lib/libSystem.B.dylib",
        "/usr/lib/libobjc.A.dylib",
        "/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation",
        "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation",
        bundle["runtimes"] + "/lib/libc++.1.dylib",
    }
    check(client == expected, f"changed stage 1 imports: {sorted(client ^ expected)}")
    expected.add(bundle["runtimes"] + "/lib/libunwind.1.dylib")
    check(libraries == expected, f"changed libraries: {sorted(libraries ^ expected)}")
    loaded = run_answer(tools, answer, [bundle["runtimes"]])
    check(loaded == runtime_images, f"unexpected stage 1 store libraries: {sorted(loaded)}")
    return {
        **inspect_seed_archives(bundle, tools, lib, archives),
        "storePaths": len(roots),
        "signedImages": len(images),
        "scripts": scripts,
        "libraries": sorted(libraries),
        "loadedStoreLibraries": sorted(map(str, loaded)),
        "stage1Program": str(answer),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--system", choices=("x86_64-darwin", "aarch64-darwin"), default="x86_64-darwin"
    )
    parser.add_argument(
        "--timing", type=Path, help="inspect a time-nix-e2e.sh run that includes seed-stage1-check"
    )
    parser.add_argument(
        "--package",
        metavar="ATTR",
        nargs="+",
        action="extend",
        help="trace Nixpkgs packages back to the seed without building them",
    )
    parser.add_argument(
        "--verify-store",
        metavar="STEP",
        help="verify inputs for downloads, prepared, llvm, bundle, stage1, stage-xclang, "
        "stage2, stage3, stage4, final, one step from --timing or 'plan' for all timed steps",
    )
    parser.add_argument(
        "--installed",
        action="store_true",
        help="verify the payload and run the stage 1 and any selected compiler checks",
    )
    parser.add_argument(
        "--final", action="store_true", help="also verify the installed final stdenv closure"
    )
    args = parser.parse_args()
    system = args.system
    try:
        plan = seed_plan(system, args.timing, args.package)
        stock = derivations(plan["hello"]["stock"])
        experiment = derivations(plan["hello"]["experiment"], plan["sigtool"])
        check_source_pins(experiment, plan, system)
        hello = compare_hello(plan, stock, experiment, system)
        # Count only the environment and its prerequisites in the stage comparison.
        stock = {key: stock[key] for key in closure(stock, plan["stock"][0]["drvPath"])}
        experiment = {
            key: experiment[key] for key in closure(experiment, plan["experiment"][0]["drvPath"])
        }
        result = compare(plan, stock, experiment, system)
        result["hello"] = hello
        if args.package:
            result["packages"] = inspect_packages(plan, stock, experiment)
        if args.timing:
            result["timedCheckpoints"] = len(plan["checkpoints"])
            result["stage1Check"] = plan["stage1Check"]
        if args.verify_store:
            result["store"] = verify_store(
                experiment, plan, args.verify_store, installed=args.installed
            )
            result["validation"] = (
                "Evaluated the seven stages and verified the requested build inputs."
            )
        if args.installed:
            bundle = experiment[Path(plan["selected"]["bundle"]).name]["env"]
            answer = Path(plan["stage1Check"]) / "bin/answer"
            result["installed"] = inspect_installed(bundle, answer)
            result["validation"] = "Evaluated the seven stages and inspected the installed handoff."
        if args.final:
            result["final"] = inspect_final(experiment, plan["experiment"])
            result["validation"] = "Evaluated the seven stages and verified the final closure."
        print(json.dumps(result, indent=2))
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Darwin stdenv comparison failed: {exc}")
