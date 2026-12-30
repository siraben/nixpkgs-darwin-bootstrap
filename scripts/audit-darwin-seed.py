#!/usr/bin/env python3
"""Check the opt-in Intel stdenv and its arm64 toolchain. No builders are started."""

import argparse
import hashlib
import json
import runpy
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
seed = runpy.run_path(str(ROOT / "scripts/audit-stage0.py"))
check = seed["check"]
store_path = seed["store_path"]
SYSTEM = "x86_64-darwin"
PACKAGES = (
    "seed-bzip2",
    "seed-response-params",
    "seed-findutils",
    "seed-jq",
    "seed-coreutils-extra",
    "seed-uname",
    "seed-xz",
    "seed-tar",
    "seed-patch",
    "seed-as",
    "seed-ld",
    "seed-sigtool",
    "seed-nm",
    "seed-libgcc",
    "seed-gcc46",
    "seed-wrapper-check",
    "seed-which",
    "seed-gcc10-source",
    "seed-gcc10",
    "seed-python",
    "seed-cmake",
    "seed-llvm-source",
    "seed-llvm",
    "seed-compiler-rt",
    "seed-runtimes",
    "seed-bootstrap-tools",
    "seed-bootstrap-unpack",
    "seed-sdk-source",
    "seed-apple-sdk",
    "seed-libcxx-headers",
)

ARM_PACKAGES = (
    "seed-compiler-rt",
    "seed-runtimes",
    "seed-llvm",
    "seed-bash",
    "seed-sigtool",
    "seed-libcxx-headers",
    "seed-file-tools",
    "seed-bootstrap-tools",
    "seed-bootstrap-unpack",
)
UNPACK = "darwin-seed-unpack"
TOOLS = "bootstrap-tools"
STAGE0 = "bootstrap-stage0-stdenv-darwin"
STAGE1 = "bootstrap-stage1-stdenv-darwin"
COMPILER = "darwin-seed-cc"
LOCALE = "bootstrap-stage0-locale"
READER = "darwin-seed-unpack-sdk"
SDK = "darwin-seed-sdk-source-14.4"
PREPARED = "darwin-seed-apple-sdk-14.4"
HEADERS = "24c87c23664b3ee05dc7a5a87d647ae476a680e4.tar.gz"
INSTALLER = "CLTools_macOSNMOS_SDK.pkg"
CXX_INSTALLER = "macOS-26.5.pkg"
CXX_HEADERS = "darwin-seed-libcxx-headers-26.4"
ARM_CXX_INSTALLER = "macOS-27.3.pkg"
ARM_CXX_HEADERS = "darwin-seed-libcxx-headers-27.0"
XZ = "xz-embedded-52f2742"
XZ_MINI = "xzminidec-52f2742"
FIND = "darwin-seed-findutils-4.2.33"
JQ = "darwin-seed-jq-1.8.2"
EXTRA = "darwin-seed-coreutils-extra-5.0"
UNAME = "darwin-seed-uname-5.0"
XZ_UTILS = "darwin-seed-xz-5.8.4"
TAR = "darwin-seed-tar-1.12"
PATCH = "darwin-seed-patch-2.5.9"
LLVM_SOURCE = "darwin-seed-llvm-source-21.1.8"
LLVM = "darwin-seed-llvm-21.1.8"
COMPILER_RT = "darwin-seed-compiler-rt-21.1.8"
RUNTIMES = "darwin-seed-runtimes-21.1.8"
ARM_BASH = "darwin-seed-bash-arm64-5.3.20"
ARM_SIGN = "darwin-seed-sigtool-arm64"
ARM_LLVM = "darwin-seed-llvm-arm64-21.1.8"
ARM_COMPILER_RT = "arm64-" + COMPILER_RT
ARM_RUNTIMES = "arm64-" + RUNTIMES
CMAKE = "darwin-seed-cmake-4.1.6"
PYTHON = "darwin-seed-python-3.11.18"
GCC10 = "darwin-seed-gcc-10.5.0"
GCC10_SOURCE = GCC10 + "-source"
GCC10_ARCHIVES = {"gcc-10.5.0.tar.xz", "gmp-6.3.0.tar.xz", "mpfr-4.2.2.tar.xz", "mpc-1.4.1.tar.xz"}
XZ_SOURCE = "52f2742ffcc8e19ad8fed94c03b8b16337b28bd0.tar.gz"
ZLIB = "zlib-1.3.2"
BZIP = "bzip2-1.0.8"
AS = "darwin-seed-as-1010.6"
SIGN = "darwin-seed-sigtool"
LD = "darwin-seed-ld"
NM = "darwin-seed-nm"
LIBGCC = "darwin-seed-libgcc-4.6.4"
GCC46 = "darwin-seed-gcc-4.6.4"
BUNDLE = "darwin-seed-bootstrap-tools"
BUNDLE_UNPACK = "darwin-seed-bootstrap-unpack"
ARM_BUNDLE = "arm64-" + BUNDLE
ARM_UNPACK = "arm64-" + BUNDLE_UNPACK
ARM_FILES = "darwin-seed-tools-arm64"
ARM_COREUTILS = "darwin-seed-coreutils-arm64-9.11"
ARM_PROGRAMS = {
    ARM_COREUTILS: "coreutils-9.11.tar.xz",
    "darwin-seed-bzip2-arm64-1.0.8": "bzip2-1.0.8.tar.gz",
    "darwin-seed-diffutils-arm64-3.12": "diffutils-3.12.tar.xz",
    "darwin-seed-findutils-arm64-4.10.0": "findutils-4.10.0.tar.xz",
    "darwin-seed-gawk-arm64-5.4.1": "gawk-5.4.1.tar.xz",
    "darwin-seed-gnugrep-arm64-3.12": "grep-3.12.tar.xz",
    "darwin-seed-gnumake-arm64-4.4.1": "make-4.4.1.tar.gz",
    "darwin-seed-gnused-arm64-4.10": "sed-4.10.tar.xz",
    "darwin-seed-gnutar-arm64-1.35": "tar-1.35.tar.xz",
    "darwin-seed-gzip-arm64-1.14": "gzip-1.14.tar.xz",
    "darwin-seed-jq-arm64-1.8.2": "jq-1.8.2.tar.gz",
    "darwin-seed-patch-arm64-2.8.1": "patch-2.8.1.tar.xz",
    "darwin-seed-xz-arm64-5.8.4": "xz-5.8.4.tar.xz",
}
# diff invokes pr. xargs uses echo when given no command.
USE_COREUTILS = {"darwin-seed-diffutils-arm64-3.12", "darwin-seed-findutils-arm64-4.10.0"}
NATIVE_TOOLS = "darwin-seed-native-tools"
BINTOOLS = "darwin-seed-bintools-1010.6"
WRAPPER_ENV = "darwin-seed-wrapper-stdenv"
LD_WRAPPER = "darwin-seed-bintools-wrapper-1010.6"
CC_WRAPPER = "darwin-seed-gcc-wrapper-4.6.4"
NATIVE_ENV = "darwin-seed-native-stdenv"
CCTOOLS = "cctools-1010.6.tar.gz"
LLVM_ARCHIVE = "llvmorg-21.1.8.tar.gz"

# Entries without an explicit URL must match a recorded pin. The two
# Apple packages use the same basename but serve different purposes.
SOURCES = {
    BZIP + ".tar.gz": "https://sourceware.org/pub/bzip2/bzip2-1.0.8.tar.gz",
    ZLIB + ".tar.gz": "https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz",
    XZ_SOURCE: None,
    "patch-2.5.9.tar.gz": None,
    "patch-2.8.1.tar.xz": None,
    **{
        archive: f"https://mirrors.kernel.org/gnu/{archive.split('-')[0]}/{archive}"
        for archive in ARM_PROGRAMS.values()
        if archive.endswith(".tar.xz") and not archive.startswith(("patch-", "xz-"))
    },
    "jq-1.8.2.tar.gz": None,
    "xz-5.8.4.tar.xz": None,
    "findutils-4.2.33.tar.gz": None,
    **dict.fromkeys(GCC10_ARCHIVES),
    INSTALLER: None,
    CXX_INSTALLER: None,
    ARM_CXX_INSTALLER: None,
    HEADERS: None,
    "which-2.23.tar.gz": "https://mirrors.kernel.org/gnu/which/which-2.23.tar.gz",
    CCTOOLS: None,
    LLVM_ARCHIVE: None,
    "Python-3.11.18.tar.xz": None,
    "cmake-4.1.6.tar.gz": None,
}
NATIVE = {TOOLS, STAGE1, AS, LD, NM, GCC10, PREPARED, FIND, UNAME}
CLANG = {TOOLS, STAGE1, LLVM, LLVM_SOURCE, CMAKE, PREPARED}
ARM_C = {TOOLS, STAGE1, LLVM, PREPARED, ARM_COMPILER_RT, NATIVE_TOOLS}
WRAPPERS = {TOOLS, WRAPPER_ENV, NATIVE_TOOLS, PREPARED, "expand-response-params"}
EDGES = {
    UNPACK: {
        "darwin-stage0-" + tool
        for tool in ("bash", "coreutils", "file-tools", "text-tools", "make")
    },
    TOOLS: {UNPACK, "darwin-stage0-cc"},
    STAGE0: {TOOLS},
    BZIP: {TOOLS, STAGE0, BZIP + ".tar.gz"},
    COMPILER: {TOOLS, STAGE0},
    LOCALE: {TOOLS, STAGE0},
    STAGE1: {TOOLS, COMPILER, LOCALE},
    "expand-response-params": {TOOLS, STAGE1, seed["EXPAND"]},
    ZLIB: {TOOLS, STAGE1, "darwin-stage0-tools", ZLIB + ".tar.gz"},
    XZ: {TOOLS, STAGE1, "hex0-raw", XZ_SOURCE},
    XZ_MINI: {TOOLS, STAGE1, XZ_SOURCE},
    EXTRA: {TOOLS, STAGE1, "darwin-stage0-tools", "coreutils-5.0.tar.gz"},
    UNAME: {TOOLS, STAGE1, "darwin-stage0-tools", "coreutils-5.0.tar.gz"},
    TAR: {
        TOOLS,
        STAGE1,
        seed["BYACC"],
        seed["FILE_TOOLS"],
        "darwin-stage0-tools",
        BZIP,
        XZ_UTILS,
        "tar-1.12.tar.gz",
    },
    XZ_UTILS: {TOOLS, STAGE1, XZ_MINI, "xz-5.8.4.tar.xz"},
    JQ: {TOOLS, STAGE1, "jq-1.8.2.tar.gz"},
    FIND: {TOOLS, STAGE1, "darwin-stage0-tools", "findutils-4.2.33.tar.gz"},
    PATCH: {TOOLS, STAGE1, "darwin-stage0-tools", "patch-2.5.9.tar.gz"},
    NATIVE_TOOLS: {TOOLS, STAGE1, EXTRA, FIND, UNAME, JQ, PATCH, TAR, BZIP, XZ_UTILS},
    BINTOOLS: {TOOLS, STAGE1, AS, LD, NM},
    WRAPPER_ENV: {TOOLS, NATIVE_TOOLS, LOCALE},
    LD_WRAPPER: {*WRAPPERS, BINTOOLS},
    CC_WRAPPER: {*WRAPPERS, LD_WRAPPER, GCC46},
    NATIVE_ENV: {TOOLS, NATIVE_TOOLS, LOCALE, BINTOOLS, CC_WRAPPER},
    "darwin-seed-wrapper-check": {TOOLS, NATIVE_ENV, PREPARED},
    "which-2.23": {TOOLS, NATIVE_ENV, "which-2.23.tar.gz"},
    BUNDLE: {TOOLS, STAGE1, NATIVE_TOOLS, SIGN, LLVM, RUNTIMES, COMPILER_RT, PREPARED},
    BUNDLE_UNPACK: {TOOLS, STAGE1, NATIVE_TOOLS},
    COMPILER_RT: CLANG,
    ARM_COMPILER_RT: CLANG,
    ARM_BASH: {*ARM_C, "bash-5.3.tar.gz", *seed["BASH_PATCHES"]},
    ARM_SIGN: ARM_C,
    **{
        tool: {*ARM_C, ARM_BASH, source} | ({ARM_COREUTILS} if tool in USE_COREUTILS else set())
        for tool, source in ARM_PROGRAMS.items()
    },
    ARM_FILES: {TOOLS, STAGE1, LLVM, ARM_BASH, *ARM_PROGRAMS},
    ARM_BUNDLE: {
        TOOLS,
        STAGE1,
        ARM_FILES,
        ARM_SIGN,
        ARM_LLVM,
        ARM_RUNTIMES,
        ARM_COMPILER_RT,
        PREPARED,
    },
    ARM_UNPACK: {TOOLS, STAGE1, ARM_FILES},
    ARM_LLVM: {*CLANG, PYTHON, UNAME, ARM_COMPILER_RT, ARM_RUNTIMES},
    ARM_RUNTIMES: {*CLANG, PYTHON, UNAME, ARM_COMPILER_RT},
    RUNTIMES: {*CLANG, PYTHON, UNAME, COMPILER_RT},
    LLVM: {*NATIVE, CMAKE, PYTHON, LLVM_SOURCE},
    LLVM_SOURCE: {TOOLS, STAGE1, "darwin-stage0-tools", LLVM_ARCHIVE},
    CMAKE: {*NATIVE, "cmake-4.1.6.tar.gz"},
    PYTHON: {*NATIVE, XZ_UTILS, "Python-3.11.18.tar.xz"},
    GCC10_SOURCE: {TOOLS, STAGE1, XZ_MINI, *GCC10_ARCHIVES},
    READER: {TOOLS, STAGE1, ZLIB, XZ},
    AS: {TOOLS, STAGE1, "darwin-stage0-tools", CCTOOLS},
    LD: {TOOLS, STAGE1},
    SIGN: {TOOLS, STAGE1},
    NM: {TOOLS, STAGE1, AS},
    LIBGCC: {
        TOOLS,
        STAGE1,
        AS,
        LD,
        NM,
        "darwin-stage0-tools",
        "darwin-stage0-cc",
        "darwin-stage0-gcc46-frontends",
    },
    GCC46: {
        TOOLS,
        STAGE1,
        AS,
        LD,
        NM,
        LIBGCC,
        PREPARED,
        "darwin-stage0-tools",
        "darwin-stage0-cc",
        "darwin-stage0-gcc46-frontends",
    },
    GCC10: {TOOLS, STAGE1, AS, LD, NM, GCC46, GCC10_SOURCE, PREPARED, FIND, "darwin-stage0-tools"},
    SDK: {TOOLS, STAGE1, READER, INSTALLER},
    PREPARED: {TOOLS, STAGE1, SDK, HEADERS, "darwin-stage0-tools"},
    CXX_HEADERS: {TOOLS, STAGE1, READER, CXX_INSTALLER},
    ARM_CXX_HEADERS: {TOOLS, STAGE1, READER, ARM_CXX_INSTALLER, "darwin-stage0-tools"},
}
HOST = {
    "/bin/sh",
    "/dev/random",
    "/dev/urandom",
    "/dev/zero",
    "/usr/lib/libSystem.B.dylib",
    "/usr/lib/system/libunc.dylib",
}


def graph():
    args = [
        "nix",
        "derivation",
        "show",
        "--recursive",
        "--offline",
        "--option",
        "allow-import-from-derivation",
        "false",
    ]
    refs = [f".#packages.{SYSTEM}.{name}" for name in PACKAGES]
    refs += [f".#packages.aarch64-darwin.{name}" for name in ARM_PACKAGES]
    result = json.loads(subprocess.check_output(args + refs, cwd=ROOT))
    return {store_path(k): v for k, v in result.get("derivations", result).items()}


def check_gcc_inputs(files):
    """Tie the only directory inputs to the driver, bootstrap headers and patches."""
    directories = {
        "gcc-modern-sysroot": ROOT / "nix/bootstrap/headers/gcc-modern-sysroot",
        "driver": ROOT / "nix/scripts/gcc-modern/driver",
        "gcc-10.5.0-patches": ROOT / "nix/patches/gcc-modern",
    }
    for source in files:
        if not source.is_dir():
            continue
        local = directories.pop(source.name[33:])
        expected = {p.relative_to(local) for p in local.rglob("*") if p.is_file()}
        if local.name == "gcc-modern":
            expected = {
                p
                for p in expected
                if p.name.startswith("gcc-10.5.0-")
                or p.name in {"darwin-unwind.patch", "prerequisites.patch"}
            }
        for path in source.rglob("*"):
            check(not path.is_symlink(), f"unexpected symlink {path}")
            if not path.is_file():
                continue
            name = path.relative_to(source)
            data = path.read_bytes()
            check(
                name in expected and b"\0" not in data and data == (local / name).read_bytes(),
                f"unexpected GCC input {name}",
            )
            expected.remove(name)
        check(not expected, f"missing files from {local}")
    check(not directories, f"missing GCC inputs {sorted(directories)}")


def audit(drvs):
    # Nixpkgs names both GitHub downloads source.tar.gz. Use their
    # pinned archive names so the two dependency edges remain distinct.
    def node_name(env):
        if env["name"] == "source.tar.gz":
            return env["url"].rsplit("/", 1)[1]
        # Clang targets both architectures from the same Intel build
        # environment. Distinguish the runtime and bootstrap outputs.
        if env["name"] in (COMPILER_RT, RUNTIMES, BUNDLE, BUNDLE_UNPACK) and env["arch"] == "arm64":
            return "arm64-" + env["name"]
        return env["name"]

    names = {key: node_name(v["env"]) for key, v in drvs.items()}
    paths = {name: key for key, name in names.items()}
    check(len(paths) == len(drvs), "duplicate derivation name")

    independent = {k: drv for k, drv in drvs.items() if names[k] in seed["EDGES"]}
    result = seed["audit"](independent, paths[seed["EXPAND"]], SYSTEM)
    extra = {name for name in paths if name not in seed["EDGES"]}
    diff = extra ^ (EDGES.keys() | SOURCES.keys())
    check(not diff, f"unexpected or missing inputs: {sorted(diff)}")
    hosts = set(result["hostPaths"])

    def env(name):
        return drvs[paths[name]]["env"]

    def out(name):
        return env(name)["out"]

    pins = {
        ARM_CXX_INSTALLER: (
            "c83c0a30f02c70b1b36bc0b82aa8216ae8e0fb51fd768ce09072d7a1d4b356ec",
            "https://swcdn.apple.com/content/downloads/08/36/142-28105-A_F0FG4R1Z8A/izhlhjech0hbdntjjczgxtbxekul3hbw4l/CLTools_macOSNMOS_SDK.pkg",
        ),
        CXX_INSTALLER: (
            "5f044578cd78a3a9b9c965a42d56bad609ee5d252e1d4e6aa7c42fc3f35fee7b",
            "https://swcdn.apple.com/content/downloads/09/08/047-91568-A_Y1CFZWQCD4/4xekpyz43i26dbp4enxfro8eb1q7wiujh5/CLTools_macOSNMOS_SDK.pkg",
        ),
    }
    for path in ("nix/pins.txt", "scripts/tarballs.txt"):
        for line in (ROOT / path).read_text().splitlines():
            digest, url = line.split()
            filename = url.rsplit("/", 1)[1]
            check(filename not in pins, f"conflicting pin for {filename}")
            pins[filename] = (digest, url)
    for line in (ROOT / "nix/darwin-stdenv/sources.txt").read_text().splitlines():
        digest, kind, url = line.split()
        archive = url.rsplit("/", 1)[1]
        if archive in (CCTOOLS, LLVM_ARCHIVE) and kind == "tar":
            check(archive not in pins, f"conflicting pin for {archive}")
            pins[archive] = (digest, url)
    for name in sorted(extra):
        drv = drvs[paths[name]]
        attrs = env(name)
        parents = {names[store_path(k)] for k in drv["inputs"]["drvs"]}
        files = [store_path(k) for k in drv["inputs"]["srcs"]]
        host = set(attrs.get("__impureHostDeps", "").split())
        check(parents == EDGES.get(name, set()), f"{name} has inputs {sorted(parents)}")
        check(not attrs.get("__noChroot") and not attrs.get("__impure"), f"impure {name}")
        if name in SOURCES:
            check(
                drv["builder"] == "builtin:fetchurl" and not host and not files,
                f"bad fetcher for {name}",
            )
            check(
                attrs["outputHashAlgo"] == "sha256" and attrs["outputHashMode"] == "flat",
                name,
            )
            if SOURCES[name] is None:
                check(
                    (attrs["outputHash"], attrs["url"]) == pins[name],
                    f"pin changed for {name}",
                )
            else:
                check(
                    attrs["url"] == SOURCES[name] and attrs["outputHash"].startswith("sha256-"),
                    name,
                )
            continue
        check(host <= HOST, f"{name} requests {sorted(host - HOST)}")
        hosts.update(host)
        if name == GCC10:
            check_gcc_inputs(files)
            files = [source for source in files if not source.is_dir()]
        for source in files:
            check(
                source.is_file() and b"\0" not in source.read_bytes(),
                f"unexpected binary {source}",
            )
        shell = {UNPACK: seed["BASH"], TOOLS: UNPACK}.get(name, TOOLS)
        check(
            drv["system"] == SYSTEM and drv["builder"] == out(shell) + "/bin/bash",
            f"builder for {name}",
        )
        if name in (
            BZIP,
            "expand-response-params",
            ZLIB,
            XZ,
            XZ_MINI,
            FIND,
            JQ,
            EXTRA,
            UNAME,
            XZ_UTILS,
            PATCH,
            GCC10_SOURCE,
            LLVM_SOURCE,
            COMPILER_RT,
            ARM_COMPILER_RT,
            ARM_BASH,
            ARM_SIGN,
            READER,
            SDK,
            CXX_HEADERS,
            ARM_CXX_HEADERS,
            AS,
            LD,
            SIGN,
            NM,
        ):
            check(attrs.get("allowedReferences") == "", f"references allowed for {name}")

    check(
        set(env(TAR)["allowedReferences"].split()) == {out(seed["FILE_TOOLS"]), out(BZIP)},
        "unexpected tar helper references",
    )
    for name, digest in (
        (CXX_HEADERS, "sha256-e5TSAlFssxVBLvg68jMt7+fpiu4Hy97TJ9GY0TLB9dw="),
        (ARM_CXX_HEADERS, "sha256-jDsSpJosY8alWhDcD09hPzAuSMf7+9+C/bPsqsYDdRk="),
    ):
        headers = env(name)
        check(
            headers["outputHashMode"] == "recursive"
            and headers["outputHash"] == digest
            and not headers["allowSubstitutes"],
            f"{name} must reproduce the pinned SDK headers and stubs",
        )
    for name in (PREPARED, RUNTIMES, ARM_RUNTIMES):
        check(env(name)["allowedReferences"] == "out", f"{name} allows external references")
    for arch, builtins, runtimes in (
        ("x86_64", COMPILER_RT, RUNTIMES),
        ("arm64", ARM_COMPILER_RT, ARM_RUNTIMES),
    ):
        check(env(builtins)["arch"] == env(runtimes)["arch"] == arch, f"wrong {arch} target")
        check(env(runtimes)["compilerRT"] == out(builtins), f"wrong {arch} builtins")
    for name in ARM_PROGRAMS:
        allowed = {"out", out(ARM_COREUTILS)} if name in USE_COREUTILS else {"out"}
        check(set(env(name)["allowedReferences"].split()) == allowed, f"references for {name}")
    for name in (ARM_BASH, ARM_SIGN, *ARM_PROGRAMS):
        check(
            env(name)["darwinArch"] == "arm64" and env(name)["compilerRT"] == out(ARM_COMPILER_RT),
            f"wrong arm64 C toolchain for {name}",
        )
    check(
        env(ARM_LLVM)["arch"] == "arm64"
        and env(ARM_LLVM)["compilerRT"] == out(ARM_COMPILER_RT)
        and env(ARM_LLVM)["cxxRuntime"] == out(ARM_RUNTIMES),
        "native Clang requires arm64 runtime libraries",
    )
    check(
        drvs[paths[TOOLS]]["args"]
        == [out(UNPACK) + "/bootstrap-tools-unpack.sh", out("darwin-stage0-cc")],
        "wrong bootstrap payload",
    )
    for stage in (STAGE0, STAGE1):
        check(
            set(env(stage)["initialPath"].split()) == {out(TOOLS)},
            f"PATH changed for {stage}",
        )
    check(
        out(COMPILER) in env(STAGE1)["defaultNativeBuildInputs"].split(),
        "missing CC setup hook",
    )
    check(not env(STAGE1)["defaultBuildInputs"], "implicit stage 1 libraries")
    for stage in (WRAPPER_ENV, NATIVE_ENV):
        check(env(stage)["initialPath"] == out(NATIVE_TOOLS), f"PATH changed for {stage}")
    check(out(CC_WRAPPER) in env(NATIVE_ENV)["defaultNativeBuildInputs"], "missing wrapper")
    for source in (SDK, GCC10_SOURCE, LLVM_SOURCE):
        check(not env(source).get("outputHash"), f"{source} could reuse a fixed output")
    return {
        "packages": list(PACKAGES),
        "arm64Packages": list(ARM_PACKAGES),
        "independent": len(independent),
        "derivations": len(drvs),
        "hostPaths": sorted(hosts),
        "bootstrapInputs": sorted(EDGES[TOOLS]),
    }


def nar_hash(path):
    return subprocess.check_output(["nix", "hash", "path", path], text=True).strip()


def check_sdk(source, prepared):
    """Compare outside the build, where the stock SDK cannot supply its input."""

    source = source.resolve(strict=True)
    prepared = prepared.resolve(strict=True)
    check(
        nar_hash(source) == "sha256-QozDiwY0Czc0g45vPD7G4v4Ra+3DujCJbSads3fJjjM=",
        "raw SDK hash differs",
    )
    check(
        {p.name for p in prepared.iterdir()} == {"Platforms", "nix-support"},
        "unexpected SDK contents",
    )
    check(
        nar_hash(prepared / "Platforms") == "sha256-4lYqC8qrGlA/h7IoKqjQwidNnOsyzqXA4ersRlqnhao=",
        "SDK platforms differ",
    )
    support = prepared / "nix-support"
    check(
        not support.is_symlink() and list(support.iterdir()) == [support / "setup-hook"],
        "unexpected setup files",
    )
    hook = support / "setup-hook"
    check(not hook.is_symlink() and hook.is_file(), "expected a regular setup hook")
    content = hook.read_bytes()
    check(content.count(bytes(prepared)) == 1, "expected one SDK self-reference")
    normalized = content.replace(bytes(prepared), b"@out@")
    check(
        hashlib.sha256(normalized).hexdigest()
        == "a60770e9aa97b68f4fe99fbc1ffb21beee2020c116ad7a21062febfbfb581cf5",
        "SDK setup hook differs",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--sdk",
        type=Path,
        nargs=2,
        metavar=("SOURCE", "PREPARED"),
        help="also verify two existing SDK outputs",
    )
    parser.add_argument(
        "--gcc10-source",
        type=Path,
        metavar="SOURCE",
        help="compare a seed extraction to the four archives unpacked with bsdtar",
    )
    args = parser.parse_args()
    try:
        report = audit(graph())
        if args.sdk:
            check_sdk(*args.sdk)
            report["sdkVerified"] = True
        if args.gcc10_source:
            check(
                nar_hash(args.gcc10_source.resolve())
                == "sha256-uibHzA3o/DXBfBYm1Qo/J4hQpZfewsuD/9nhlQ11sH8=",
                "GCC 10 source tree differs",
            )
            report["gcc10SourceVerified"] = True
        print(json.dumps(report, indent=2))
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Darwin seed audit failed: {exc}")
