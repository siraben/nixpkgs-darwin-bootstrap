#!/usr/bin/env python3
"""Check the build graph before running it. This does not attest runtime behavior."""

import argparse
import hashlib
import json
import subprocess
import sys
from functools import cache
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STORE = Path("/nix/store")
SEEDS = {"x86_64-darwin": "amd64", "aarch64-darwin": "aarch64"}
MES = "mes-0.28.tar.gz"
MAKE = "make-4.4.1.tar.gz"
EXPAND = "darwin-stage0-expand-response-params"
BASH = "darwin-stage0-bash"
BYACC = "darwin-stage0-byacc"
BYACC_SRC = "byacc-20260126.tgz"
COREUTILS = "darwin-stage0-coreutils"
FILE_TOOLS = "darwin-stage0-file-tools"
COREUTILS_PATCHES = (
    "modechange.patch",
    "mbstate.patch",
    "ls-strcmp.patch",
    "touch-dereference.patch",
    "expr-strcmp.patch",
    "sort-locale.patch",
    "uniq-fopen.patch",
)
BASH_PATCHES = tuple(f"bash53-{n:03d}" for n in range(1, 21))
# These packages have individual builders outside the step manifest.
# Preserve order for patch sets, even when the graph has the right edges.
PACKAGE_INPUTS = {
    COREUTILS: {
        "tools": ("darwin-stage0-make",),
        "src": ("coreutils-5.0.tar.gz",),
        "makefile": ("main.mk",),
        "patches": COREUTILS_PATCHES,
    },
    BYACC: {
        "tools": ("darwin-stage0-text-tools",),
        "src": (BYACC_SRC,),
    },
    FILE_TOOLS: {
        "tools": ("darwin-stage0-text-tools",),
        "byacc": (BYACC,),
        "coreutils": (COREUTILS,),
        "diffutils": ("diffutils-2.7.tar.gz",),
        "gzip": ("gzip-1.2.4.tar.gz",),
        "tar": ("tar-1.12.tar.gz",),
    },
    BASH: {
        "tools": ("darwin-stage0-text-tools",),
        "byacc": (BYACC,),
        "coreutils": (COREUTILS,),
        "files": (FILE_TOOLS,),
        "src": ("bash-5.3.tar.gz",),
        "releases": BASH_PATCHES,
    },
}
PACKAGE_FILES = {
    COREUTILS: {
        "script": ("nix/coreutils/build.sh",),
        "darwinPatches": (
            "nix/patches/coreutils-touch.patch",
            "nix/patches/coreutils-hash-no-float.patch",
            "nix/patches/coreutils-env.patch",
        ),
    },
    FILE_TOOLS: {
        "script": ("nix/file-tools/build.sh",),
        "ustar": ("nix/file-tools/ustar.patch",),
        "pax": ("nix/file-tools/pax.patch",),
        "groupLookup": ("nix/file-tools/group.patch",),
    },
    BYACC: {"script": ("nix/byacc/build.sh",)},
    BASH: {
        "script": ("nix/bash/build.sh",),
        "converter": ("nix/bash/context.awk",),
        "pipeSize": ("nix/bash/pipe-size.patch",),
        "grammar": ("nix/bash/byacc.patch",),
        "jobControl": ("nix/bash/job-control.c",),
        "compat": ("nix/bash/bootstrap.patch",),
        "ranlib": ("scripts/boot-ranlib",),
    },
}
NYACC = "nyacc-4.0.0.tar.gz"
TEXT_SOURCES = {"sed-4.0.9.tar.gz", "grep-2.4.tar.gz", "oyacc-6.6.tar.gz", "gawk-3.0.4.tar.gz"}
GCC46_SOURCES = {"gcc-4.6.4.tar.bz2", "gmp-4.3.2.tar.bz2", "mpfr-2.4.2.tar.bz2", "mpc-0.8.1.tar.gz"}


# Explicit direct edges, including fixed-output sources. In particular there
# is no implicit allowance for a "bootstrap" package, compiler or shell.
# Native builders have no shell. Record the ordered command line as well
# as the graph edges so the audit also checks what catm concatenates.
def native(name):
    return "hex0-raw" if name == "raw" else f"darwin-stage0-{name}-aarch64"


ARM_LIBC = "../../M2libc/aarch64"
ARM_C = "../../M2libc/Darwin/bootstrap.c"
ARM_RUNTIME = ("runtime.M1", f"{ARM_LIBC}/libc-core-Darwin.M1")
UPSTREAM = "../../../sources/stage0-posix"
M2_FILES = (
    "cc_globals",
    "cc_reader",
    "cc_strings",
    "cc_types",
    "cc_emit",
    "cc_core",
    "cc_macro",
    "cc",
)
OUTPUT = "/1rz4g4znpzjwh1xymhjpm42vipw92pr73vdgl6xs1hycac8kf2n9"


def linked(name, *inputs):
    return {
        native(f"{name}-body"): ("m0", f"@{name}-source" if inputs else "cc.M1", "out"),
        native(f"{name}-image"): ("catm", "out", "header.hex0", f"@{name}-body"),
        native(f"{name}-unsigned"): ("hex2", f"@{name}-image", "out"),
        native(name): ("macho", f"@{name}-unsigned", "out"),
        **({native(f"{name}-source"): ("catm", "out", *inputs)} if inputs else {}),
    }


NATIVE = {
    native("hex1"): ("raw", "image:hex1.hex0", "out"),
    native("hex2"): ("hex1", "image:hex2.hex1", "out"),
    native("m0"): ("hex2", "image:m0.hex2", "out"),
    native("catm"): ("hex2", "image:catm.hex2", "out"),
    native("macho"): ("hex2", "image:macho.hex2", "out"),
    **linked("cc"),
    native("return42-m1"): ("cc", "return42.c", "out"),
    **linked("return42", "runtime.M1", "@return42-m1"),
    native("compare-c"): ("catm", "out", ARM_C, "compare.c"),
    native("compare-m1"): ("cc", "@compare-c", "out"),
    **linked("compare", *ARM_RUNTIME, "@compare-m1"),
    native("m2-c"): (
        "catm",
        "out",
        ARM_C,
        f"{UPSTREAM}/M2-Planet/cc.h",
        f"{UPSTREAM}/M2libc/bootstrappable.c",
        *(f"{UPSTREAM}/M2-Planet/{file}.c" for file in M2_FILES),
    ),
    native("m2-0-m1"): ("cc", "@m2-c", "out"),
    **linked("m2-0", *ARM_RUNTIME, "@m2-0-m1"),
    native("m2"): ("compare", "@m2-1", "@m2-2", "out"),
}
NATIVE[native("expand-response-params")] = ("install", "@expand", "=expand-response-params", "out")
for name, source in (("install", "install.c"), ("expand", "../expand-response-params.c")):
    NATIVE[native(f"{name}-c")] = ("catm", "out", ARM_C, source)
for name, compiler, source in (
    ("m2-1", "m2-0", "m2-c"),
    ("m2-2", "m2-1", "m2-c"),
    ("install", "m2", "install-c"),
    ("expand", "m2", "expand-c"),
):
    NATIVE[native(f"{name}-m1")] = (
        compiler,
        "=-A",
        "=aarch64-darwin",
        "=--bootstrap-mode",
        "=-f",
        f"@{source}",
        "=-o",
        "out",
    )
    NATIVE.update(
        linked(
            name,
            *ARM_RUNTIME,
            f"{UPSTREAM}/M2libc/aarch64/aarch64_defs.M1",
            f"{ARM_LIBC}/aarch64_defs.M1",
            f"@{name}-m1",
        )
    )

EDGES = {
    **{
        name: {native(builder)} | {native(a[1:]) for a in args if a.startswith("@")}
        for name, (builder, *args) in NATIVE.items()
    },
    "hex0-raw": set(),
    MES: set(),
    MAKE: set(),
    **{name: set().union(*fields.values()) for name, fields in PACKAGE_INPUTS.items()},
    EXPAND: {"darwin-stage0-tools"},
    "darwin-stage0-make": {"darwin-stage0-cc", MAKE},
    **{src: set() for src in TEXT_SOURCES | GCC46_SOURCES},
    "darwin-stage0-text-tools": {"darwin-stage0-make", *TEXT_SOURCES},
    "darwin-stage0-gcc46-frontends": {"darwin-stage0-text-tools", *GCC46_SOURCES},
    "darwin-stage0-gcc46": {"darwin-stage0-gcc46-frontends"},
    NYACC: set(),
    "darwin-stage0-cc": {"darwin-stage0-tinycc"},
    "darwin-stage0-tools": {"hex0-raw"},
    "darwin-stage0-mes": {"darwin-stage0-tools", MES, NYACC},
    "darwin-stage0-libc": {"darwin-stage0-mes"},
    "darwin-stage0-libc-tcc": {"darwin-stage0-libc"},
    "darwin-stage0-tinycc-m1": {"darwin-stage0-mes"},
    "darwin-stage0-tinycc": {"darwin-stage0-tinycc-m1", "darwin-stage0-libc-tcc"},
}
for package in PACKAGE_INPUTS:
    for dependency in EDGES[package]:
        EDGES.setdefault(dependency, set())

# Check each stage separately. For example, Mes may use tar to unpack
# its sources. That does not give an assembler permission to use tar.
RUNTIME = {"/usr/lib/libSystem.B.dylib"}
SHELL = RUNTIME | {"/bin/bash", "/bin/sh"}
FILES = SHELL | {
    "/bin/cat",
    "/bin/chmod",
    "/bin/cp",
    "/bin/dd",
    "/bin/ln",
    "/bin/mkdir",
    "/bin/mv",
    "/bin/rm",
    "/usr/bin/cmp",
    "/usr/bin/install",
    "/usr/bin/wc",
}
CHECKS = FILES | {"/usr/bin/grep"}
MESCC = CHECKS | {"/usr/bin/tr"}
ARCHIVES = {"/usr/bin/bsdtar", "/usr/bin/tar", "/usr/bin/tail"}
OBJECTS = {"/usr/bin/od", "/usr/bin/tr"}
DRIVER = FILES | {
    "/usr/bin/basename",
    "/usr/bin/cksum",
    "/usr/bin/dirname",
    "/usr/bin/mktemp",
    "/usr/bin/readlink",
}
CONFIGURE = {
    "/bin/date",
    "/bin/echo",
    "/bin/expr",
    "/bin/hostname",
    "/bin/ls",
    "/bin/pwd",
    "/bin/rmdir",
    "/bin/sleep",
    "/bin/test",
    "/usr/bin/comm",
    "/usr/bin/cut",
    "/usr/bin/diff",
    "/usr/bin/env",
    "/usr/bin/find",
    "/usr/bin/head",
    "/usr/bin/printf",
    "/usr/bin/sort",
    "/usr/bin/tail",
    "/usr/bin/touch",
    "/usr/bin/true",
    "/usr/bin/uname",
    "/usr/bin/uniq",
    "/usr/bin/xargs",
}
HOST_TOOLS = {
    "darwin-stage0-tools": CHECKS,
    EXPAND: CHECKS,
    "darwin-stage0-mes": CHECKS | ARCHIVES,
    "darwin-stage0-libc": MESCC,
    "darwin-stage0-libc-tcc": MESCC,
    "darwin-stage0-tinycc-m1": MESCC,
    "darwin-stage0-tinycc": CHECKS | OBJECTS,
    "darwin-stage0-cc": CHECKS | DRIVER,
    "darwin-stage0-make": CHECKS | DRIVER | ARCHIVES,
    "darwin-stage0-text-tools": DRIVER | ARCHIVES,
    COREUTILS: DRIVER | ARCHIVES | {"/usr/bin/stat"},
    BYACC: DRIVER | ARCHIVES,
    FILE_TOOLS: SHELL | {"/usr/bin/mktemp", "/usr/bin/bsdtar", "/usr/bin/tar"},
    BASH: SHELL | {"/usr/bin/mktemp", "/usr/bin/uname"},
    "darwin-stage0-gcc46-frontends": DRIVER | OBJECTS | CONFIGURE | ARCHIVES,
    "darwin-stage0-gcc46": DRIVER | OBJECTS | CONFIGURE,
}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def first_requests(declared):
    """A host path can first appear on more than one independent branch."""

    @cache
    def inherited(stage):
        return set().union(*(declared[p] | inherited(p) for p in EDGES[stage]))

    return {
        stage: sorted(new) for stage, paths in declared.items() if (new := paths - inherited(stage))
    }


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
        text = text[len(prefix) :]
    else:
        check(text == (root / spec).read_text(), f"unexpected source for {spec}")
        return
    signature = (root / "signature.hex0").read_text()
    zeros, separator, trailer = text.partition(signature)
    check(
        separator and set(zeros) <= set("0\n") and zeros.count("0") % 2 == 0,
        f"unexpected padding or CodeDirectory for {spec}",
    )
    hashes = trailer.strip("\n").splitlines()
    check(
        len(hashes) == 3 and len(hashes[0]) == 64 and set(hashes[0]) <= set("0123456789abcdef"),
        f"invalid page hash for {spec}",
    )
    check(
        bytes.fromhex("".join(hashes[1:]))
        == bytes.fromhex("fade0c010000000c00000000fade0b0100000008") + bytes(11),
        f"unexpected signature slots for {spec}",
    )


def native_command(drv, parents, sources):
    name = drv["env"]["name"]
    builder, *args = NATIVE[name]
    check(drv["builder"] == parents[native(builder)], f"unexpected builder for {name}")
    check(len(drv["args"]) == len(args), f"wrong argument count for {name}")
    files = set()
    for spec, value in zip(args, drv["args"]):
        if spec == "out":
            # Nix serializes builtins.placeholder "out" before rewriting it.
            check(value == OUTPUT, f"unexpected output argument for {name}")
        elif spec.startswith("="):
            check(value == spec[1:], f"unexpected argument for {name}")
        elif spec.startswith("@"):
            check(value == parents[native(spec[1:])], f"unexpected input {spec} for {name}")
        else:
            path = store_path(value)
            check(path in sources, f"undeclared source for {name}")
            native_text(spec, path.read_text())
            files.add(path)
    check(files == sources, f"unexpected source inputs for {name}")
    return len(files)


def package_inputs(name, script, sources, env, outputs):
    for key, inputs in PACKAGE_INPUTS[name].items():
        check(env[key].split() == [outputs[i] for i in inputs], f"wrong {key} for {name}")

    files = set()
    for key, names in PACKAGE_FILES[name].items():
        paths = [script] if key == "script" else list(map(store_path, env[key].split()))
        check(len(paths) == len(names), f"wrong number of {key} files for {name}")
        for path, local in zip(paths, names, strict=True):
            check(path.read_bytes() == (ROOT / local).read_bytes(), f"wrong content for {local}")
            files.add(path)
    check(files == sources, f"unexpected source inputs for {name}")
    return len(files)


def audit(data, target, system, seed_system=None):
    seed_system = seed_system or system
    raw = "hex0-raw"
    if seed_system != system:
        raw += f"-{SEEDS[seed_system]}-to-{SEEDS[system]}"

    def node_name(drv):
        name = drv["env"]["name"]
        return "hex0-raw" if name == raw else name

    drvs = data.get("derivations", data)
    graph = {store_path(k): v for k, v in drvs.items()}
    check(target in graph, f"missing root {target}")
    pins = {}
    for manifest in ("scripts/tarballs.txt", "nix/pins.txt"):
        for line in (ROOT / manifest).read_text().splitlines():
            digest, url = line.split()
            filename = url.rsplit("/", 1)[1]
            check(filename not in pins, f"duplicate pin for {filename}")
            pins[filename] = (digest, url)
    seen = set()
    declared = {}
    files = {}
    for drv in graph.values():
        env = drv["env"]
        name = node_name(drv)
        check(name in EDGES, f"unexpected derivation {name}")
        check(name not in seen, f"duplicate derivation {name}")
        seen.add(name)
        inputs = drv.get("inputs", {})
        deps = inputs.get("drvs", drv.get("inputDrvs", {}))
        parents = {node_name(graph[store_path(d)]) for d in deps}
        check(parents == EDGES[name], f"{name} depends on {sorted(parents)}")
        sources = {store_path(s) for s in inputs.get("srcs", drv.get("inputSrcs", []))}
        host = set(env.get("__impureHostDeps", "").split())
        native_builder = name in NATIVE or name == "hex0-raw"
        allowed = RUNTIME if native_builder else HOST_TOOLS.get(name, set())
        check(host <= allowed, f"{name} unexpected host paths {sorted(host - allowed)}")
        declared[name] = host
        for key in ("__noChroot", "__sandboxProfile", "__impure", "__structuredAttrs"):
            check(not env.get(key), f"{name} uses {key}")
        if name in pins:
            check(
                drv["builder"] == "builtin:fetchurl" and not sources and not host,
                f"{name} uses extra fetch inputs",
            )
            check(
                (env["outputHash"], env["url"]) == pins[name]
                and env["outputHashAlgo"] == "sha256"
                and env["outputHashMode"] == "flat",
                f"wrong pin for {name}",
            )
            continue
        platform = seed_system if name == "hex0-raw" else system
        check(drv["system"] == platform, f"unexpected platform for {name}")
        if native_builder:
            check(host == RUNTIME, f"{name} must declare libSystem")
        if name in NATIVE:
            check(system == "aarch64-darwin", f"unexpected system for {name}")
            outputs = {
                node_name(graph[store_path(d)]): graph[store_path(d)]["env"]["out"] for d in deps
            }
            files[name] = native_command(drv, outputs, sources)
            continue
        if name == "hex0-raw":
            check(env["name"] == raw, "wrong seed derivation")
            check(len(drv["args"]) == 2 and drv["args"][1] == OUTPUT, "unexpected seed arguments")
            seed = store_path(drv["builder"])
            listing = store_path(drv["args"][0])
            stem = f"hex0-{SEEDS[seed_system]}-darwin"
            pin = (ROOT / "seed" / (stem + ".sha256")).read_text().strip()
            check(
                sources == {seed, listing} and hashlib.sha256(seed.read_bytes()).hexdigest() == pin,
                "unexpected seed inputs",
            )
            assembled = f"hex0-{SEEDS[system]}-darwin"
            check(
                (ROOT / "nix/hex0" / (assembled + ".hex0")).read_bytes() == listing.read_bytes(),
                "unexpected hex0 listing",
            )
            expected = subprocess.check_output(
                ["nix", "hash", "path", ROOT / "seed" / assembled], text=True
            ).strip()
            check(
                env["outputHashMode"] == "recursive"
                and env["outputHashAlgo"] == "sha256"
                and env["outputHash"] == expected,
                "wrong executable output pin",
            )
            continue
        check(drv["builder"] == "/bin/sh" and len(drv["args"]) == 1, f"wrong builder for {name}")
        script = store_path(drv["args"][0])
        if name in PACKAGE_INPUTS:
            outputs = {
                node_name(graph[store_path(d)]): graph[store_path(d)]["env"]["out"] for d in deps
            }
            files[name] = package_inputs(name, script, sources, env, outputs)
            continue
        tree = store_path(env["inputs"])
        recipe = "builder.sh"
        if name == EXPAND:
            recipe = "intel-expand.sh"
            parent = graph[store_path(next(iter(deps)))]["env"]
            check(
                env["tools"] == parent["out"] and env["inputs"] == parent["inputs"],
                "wrong Intel wrapper tools",
            )
            src = store_path(env["src"])
            check(
                src in sources
                and src.read_bytes() == (ROOT / "nix/stage0/expand-response-params.c").read_bytes(),
                "wrong Intel wrapper source",
            )
            sources.remove(src)
        check(sources == {script, tree}, f"unexpected source inputs for {name}")
        check(
            script.read_bytes() == (ROOT / "nix/stage0" / recipe).read_bytes(),
            f"unexpected script for {name}",
        )
        files[name] = text_tree(tree)
    check("hex0-raw" in seen, "graph has no seed")
    return {
        "system": system,
        "seedSystem": seed_system,
        "target": str(target),
        "derivations": sorted(raw if name == "hex0-raw" else name for name in seen),
        "hostPaths": sorted(set().union(*declared.values())),
        "firstHostRequests": first_requests(declared),
        "textFiles": files,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", nargs="?")
    parser.add_argument("--system", choices=SEEDS, default="x86_64-darwin")
    parser.add_argument("--seed-system", choices=SEEDS)
    args = parser.parse_args()
    stage = args.stage or ("m2" if args.system == "aarch64-darwin" else "make")
    target = Path(
        subprocess.check_output(
            [
                "nix-instantiate",
                str(ROOT / "nix/stage0"),
                "--argstr",
                "system",
                args.system,
                "--argstr",
                "seedSystem",
                args.seed_system or args.system,
                "-A",
                stage,
            ],
            text=True,
        ).strip()
    )
    data = json.loads(subprocess.check_output(["nix", "derivation", "show", "--recursive", target]))
    print(json.dumps(audit(data, target, args.system, args.seed_system), indent=2, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError) as exc:
        sys.exit(f"stage0 audit failed: {exc}")
