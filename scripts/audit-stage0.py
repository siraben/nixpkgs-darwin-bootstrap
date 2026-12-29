#!/usr/bin/env python3
"""Check the build graph before running it. This does not attest runtime behavior."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
STORE = Path("/nix/store")
SEEDS = {"x86_64-darwin": "amd64", "aarch64-darwin": "aarch64"}
MES = "mes-0.27.1.tar.gz"
MAKE = "make-4.4.1.tar.gz"
NYACC = "nyacc-1.09.1.tar.gz"
# Explicit direct edges, including fixed-output sources. In particular there
# is no implicit allowance for a "bootstrap" package, compiler or shell.
# Native builders have no shell. Record the ordered command line as well
# as the graph edges so the audit also checks what catm concatenates.
def native(name):
    return "hex0-raw" if name == "raw" else f"darwin-stage0-{name}-aarch64"


NATIVE = {
    native("hex1"): ("raw", "image:hex1.hex0", "out"),
    native("hex2"): ("hex1", "image:hex2.hex1", "out"),
    native("m0"): ("hex2", "image:m0.hex2", "out"),
    native("catm"): ("hex2", "image:catm.hex2", "out"),
    native("cc-body"): ("m0", "cc.M1", "out"),
    native("cc-image"): ("catm", "out", "header32.hex0", "@cc-body", "tail:32"),
    native("cc"): ("hex2", "@cc-image", "out"),
    native("return42-m1"): ("cc", "return42.c", "out"),
    native("return42-source"): ("catm", "out", "runtime.M1", "@return42-m1"),
    native("return42-body"): ("m0", "@return42-source", "out"),
    native("return42-image"): ("catm", "out", "header.hex0", "@return42-body", "tail:16"),
    native("return42"): ("hex2", "@return42-image", "out"),
}
EDGES = {
    **{name: {native(builder)} | {native(a[1:]) for a in args if a.startswith("@")}
       for name, (builder, *args) in NATIVE.items()},
    "hex0-raw": set(),
    MES: set(),
    MAKE: set(),
    "darwin-stage0-make": {"darwin-stage0-cc", MAKE},
    NYACC: set(),
    "darwin-stage0-cc": {"darwin-stage0-tinycc"},
    "darwin-stage0-tools": {"hex0-raw"},
    "darwin-stage0-mes": {"darwin-stage0-tools", MES, NYACC},
    "darwin-stage0-libc": {"darwin-stage0-mes"},
    "darwin-stage0-libc-tcc": {"darwin-stage0-mes"},
    "darwin-stage0-tinycc-m1": {"darwin-stage0-mes"},
    "darwin-stage0-tinycc": {"darwin-stage0-tinycc-m1", "darwin-stage0-libc-tcc"},
}
HOST = set("""
    /bin/sh /bin/bash /usr/lib/libSystem.B.dylib
    /bin/cat /bin/chmod /bin/cp /bin/dd /bin/ln /bin/mkdir /bin/mv /bin/rm
    /usr/bin/basename /usr/bin/cksum /usr/bin/dirname /usr/bin/mktemp /usr/bin/readlink
    /usr/bin/bsdtar /usr/bin/cmp /usr/bin/grep /usr/bin/install /usr/bin/od
    /usr/bin/openssl /usr/bin/tail /usr/bin/tar /usr/bin/tr /usr/bin/wc
""".split())


def check(condition, message):
    if not condition:
        raise ValueError(message)


def store_path(path):
    # Nix 2.36 reports bare store names. Older versions report full paths.
    path = STORE / path
    check(path.parent == STORE and path.name[32:33] == "-", f"invalid store path {path}")
    return path


def text_tree(root):
    root = root.resolve(strict=True)
    count = 0
    for path in root.rglob("*"):
        if path.is_symlink():
            check(not path.readlink().is_absolute(), f"absolute symlink {path}")
            path.resolve(strict=True).relative_to(root)
        elif path.is_file():
            check(b"\0" not in path.read_bytes(), f"binary input {path}")
            count += 1
    check(count, f"empty input {root}")
    return count


def native_text(spec, text):
    root = ROOT / "nix/stage0/aarch64"
    if spec.startswith("image:"):
        body = (root / spec.split(":")[1]).read_text()
        prefix = (root / "header.hex0").read_text() + "\n" + body + "\n"
        check(text.startswith(prefix), f"unexpected assembly for {spec}")
        text = text[len(prefix):]
    elif not spec.startswith("tail:"):
        check(text == (root / spec).read_text(), f"unexpected source for {spec}")
        return
    two_pages = spec == "tail:32"
    signature = (root / ("signature32.hex0" if two_pages else "signature.hex0")).read_text()
    zeros, separator, trailer = text.partition(signature)
    check(separator and set(zeros) <= set("0\n") and zeros.count("0") % 2 == 0,
          f"unexpected padding or CodeDirectory for {spec}")
    hashes = trailer.strip("\n").splitlines()
    pages = 2 if two_pages else 1
    check(len(hashes) == pages + 2 and all(len(v) == 64 and set(v) <= set("0123456789abcdef")
                                          for v in hashes[:pages]), f"invalid page hash for {spec}")
    check(bytes.fromhex("".join(hashes[pages:])) ==
          bytes.fromhex("fade0c010000000c00000000fade0b0100000008") + bytes(11),
          f"unexpected signature slots for {spec}")


def native_command(drv, parents, sources):
    name = drv["env"]["name"]
    builder, *args = NATIVE[name]
    check(drv["builder"] == parents[native(builder)], f"unexpected builder for {name}")
    check(len(drv["args"]) == len(args), f"wrong argument count for {name}")
    files = set()
    for spec, value in zip(args, drv["args"]):
        if spec == "out":
            # Nix serializes builtins.placeholder "out" before rewriting it.
            check(value == "/1rz4g4znpzjwh1xymhjpm42vipw92pr73vdgl6xs1hycac8kf2n9",
                  f"unexpected output argument for {name}")
        elif spec.startswith("@"):
            check(value == parents[native(spec[1:])], f"unexpected input {spec} for {name}")
        else:
            path = store_path(value)
            check(path in sources, f"undeclared source for {name}")
            native_text(spec, path.read_text())
            files.add(path)
    check(files == sources, f"unexpected source inputs for {name}")
    return len(files)


def audit(data, target, system):
    drvs = data.get("derivations", data)
    graph = {store_path(k): v for k, v in drvs.items()}
    check(target in graph, f"missing root {target}")
    pins = {}
    for line in (ROOT / "scripts/tarballs.txt").read_text().splitlines():
        digest, url = line.split()
        pins[url.rsplit("/", 1)[1]] = (digest, url)
    seen = set()
    hosts = set()
    files = {}
    for path, drv in graph.items():
        env = drv["env"]
        name = env["name"]
        check(name in EDGES, f"unexpected derivation {name}")
        check(name not in seen, f"duplicate derivation {name}")
        seen.add(name)
        inputs = drv.get("inputs", {})
        deps = inputs.get("drvs", drv.get("inputDrvs", {}))
        parents = {graph[store_path(d)]["env"]["name"] for d in deps}
        check(parents == EDGES[name], f"{name} depends on {sorted(parents)}")
        sources = {store_path(s) for s in inputs.get("srcs", drv.get("inputSrcs", []))}
        host = set(env.get("__impureHostDeps", "").split())
        check(host <= HOST, f"{name} unexpected host paths {sorted(host - HOST)}")
        hosts.update(host)
        for key in ("__noChroot", "__sandboxProfile", "__impure", "__structuredAttrs"):
            check(not env.get(key), f"{name} uses {key}")
        if name in pins:
            check(drv["builder"] == "builtin:fetchurl" and not sources and not host,
                  f"{name} uses extra fetch inputs")
            check((env["outputHash"], env["url"]) == pins[name] and
                  env["outputHashAlgo"] == "sha256" and env["outputHashMode"] == "flat",
                  f"wrong pin for {name}")
            continue
        check(drv["system"] == system, f"unexpected platform for {name}")
        if name in NATIVE or name == "hex0-raw":
            check(host == {"/usr/lib/libSystem.B.dylib"}, f"{name} uses extra host tools")
        if name in NATIVE:
            check(system == "aarch64-darwin", f"unexpected system for {name}")
            outputs = {graph[store_path(d)]["env"]["name"]: graph[store_path(d)]["env"]["out"]
                       for d in deps}
            files[name] = native_command(drv, outputs, sources)
            continue
        if name == "hex0-raw":
            check(len(drv["args"]) == 2, f"unexpected assembler arguments for {name}")
            seed = store_path(drv["builder"])
            listing = store_path(drv["args"][0])
            stem = f"hex0-{SEEDS[system]}-darwin"
            pin = (ROOT / "seed" / (stem + ".sha256")).read_text().strip()
            check(sources == {seed, listing} and hashlib.sha256(seed.read_bytes()).hexdigest() == pin,
                  "unexpected seed inputs")
            check((ROOT / "nix/hex0" / (stem + ".hex0")).read_bytes() == listing.read_bytes(),
                  "unexpected hex0 listing")
            continue
        check(drv["builder"] == "/bin/sh" and len(drv["args"]) == 1, f"wrong builder for {name}")
        script = store_path(drv["args"][0])
        tree = store_path(env["inputs"])
        check(sources == {script, tree}, f"unexpected source inputs for {name}")
        check(script.read_bytes() == (ROOT / "nix/stage0/builder.sh").read_bytes(),
              f"unexpected script for {name}")
        files[name] = text_tree(tree)
    check("hex0-raw" in seen, "graph has no seed")
    return {"system": system, "target": str(target), "derivations": sorted(seen),
            "hostPaths": sorted(hosts), "textFiles": files}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", nargs="?")
    parser.add_argument("--system", choices=SEEDS, default="x86_64-darwin")
    args = parser.parse_args()
    stage = args.stage or ("return42" if args.system == "aarch64-darwin" else "make")
    target = Path(subprocess.check_output([
        "nix-instantiate", str(ROOT / "nix/stage0"), "--argstr", "system", args.system,
        "-A", stage,
    ], text=True).strip())
    data = json.loads(subprocess.check_output(["nix", "derivation", "show", "--recursive", target]))
    print(json.dumps(audit(data, target, args.system), indent=2, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError) as exc:
        sys.exit(f"stage0 audit failed: {exc}")
