#!/usr/bin/env python3
"""Check the opt-in Intel and Arm toolchains. No builders are started."""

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
    "seed-bash",
    "seed-coreutils",
    "seed-file-tools",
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
SEED_TOOLS = "darwin-stage0-tools"
STAGE0 = "bootstrap-stage0-stdenv-darwin"
STAGE1 = "bootstrap-stage1-stdenv-darwin"
ARM_SHELL = "darwin-seed-build-shell-arm64-5.3.20"
ARM_ENV = "darwin-seed-arm64-stdenv"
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
FILES = "darwin-seed-tools-x86_64"
ARM_FILES = "darwin-seed-tools-arm64"
GNU_SOURCES = {
    "coreutils": "coreutils-9.11.tar.xz",
    "bzip2": "bzip2-1.0.8.tar.gz",
    "diffutils": "diffutils-3.12.tar.xz",
    "findutils": "findutils-4.10.0.tar.xz",
    "gawk": "gawk-5.4.1.tar.xz",
    "gnugrep": "grep-3.12.tar.xz",
    "gnumake": "make-4.4.1.tar.gz",
    "gnused": "sed-4.10.tar.xz",
    "gnutar": "tar-1.35.tar.xz",
    "gzip": "gzip-1.14.tar.xz",
    "jq": "jq-1.8.2.tar.gz",
    "patch": "patch-2.8.1.tar.xz",
    "xz": "xz-5.8.4.tar.xz",
}
# diff invokes pr. xargs uses echo when given no command.
USE_COREUTILS = {"diffutils", "findutils"}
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
        for archive in GNU_SOURCES.values()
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
INTEL_BUILD = {TOOLS, STAGE1}
ARM_BUILD = {ARM_SHELL, ARM_ENV}
CLANG = {LLVM, LLVM_SOURCE, CMAKE, PREPARED}
NATIVE_C = {LLVM, PREPARED, NATIVE_TOOLS}
WRAPPERS = {TOOLS, WRAPPER_ENV, NATIVE_TOOLS, PREPARED, "expand-response-params"}


def bash_package(arch):
    return f"darwin-seed-bash-{arch}-5.3.20"


def allocator(arch):
    return f"darwin-seed-codesign-allocate-{arch}-1010.6"


def program(arch, tool):
    version = GNU_SOURCES[tool].split(".tar.")[0].split("-")[-1]
    return f"darwin-seed-{tool}-{arch}-{version}"


def file_programs(arch):
    yield bash_package(arch)
    yield allocator(arch)
    for tool in GNU_SOURCES:
        yield program(arch, tool)


def file_tools(arch, builtins, files):
    build = ARM_BUILD if arch == "arm64" else INTEL_BUILD
    compiler = {*build, *NATIVE_C, builtins}
    bash = bash_package(arch)
    edges = {
        bash: {*compiler, "bash-5.3.tar.gz", *seed["BASH_PATCHES"]},
        allocator(arch): {*compiler, CCTOOLS},
        files: {*build, LLVM, *file_programs(arch)},
    }
    for tool, source in GNU_SOURCES.items():
        parents = {*compiler, bash, source}
        if tool in USE_COREUTILS:
            parents.add(program(arch, "coreutils"))
        edges[program(arch, tool)] = parents
    return edges


# Naming each program in allowedRequisites makes it a direct input to
# both the unpacker and the bundle, even though they use the links in FILES.
UNPACK_INPUTS = {*INTEL_BUILD, FILES, *file_programs("x86_64")}
ARM_UNPACK_INPUTS = {*ARM_BUILD, ARM_FILES, *file_programs("arm64")}

EDGES = {
    UNPACK: {
        "darwin-stage0-" + tool
        for tool in ("bash", "coreutils", "file-tools", "text-tools", "make")
    },
    TOOLS: {UNPACK, "darwin-stage0-cc"},
    STAGE0: {TOOLS},
    BZIP: {TOOLS, STAGE0, SEED_TOOLS, BZIP + ".tar.gz"},
    COMPILER: {TOOLS, STAGE0},
    LOCALE: {TOOLS, STAGE0},
    STAGE1: {TOOLS, COMPILER, LOCALE},
    ARM_SHELL: {*INTEL_BUILD, *NATIVE_C, "bash-5.3.tar.gz", *seed["BASH_PATCHES"]},
    ARM_ENV: {ARM_SHELL, TOOLS, COMPILER, LOCALE},
    "expand-response-params": {TOOLS, STAGE1, seed["EXPAND"]},
    ZLIB: {TOOLS, STAGE1, SEED_TOOLS, ZLIB + ".tar.gz"},
    XZ: {TOOLS, STAGE1, "hex0-raw", XZ_SOURCE},
    XZ_MINI: {TOOLS, STAGE1, XZ_SOURCE},
    EXTRA: {TOOLS, STAGE1, SEED_TOOLS, "coreutils-5.0.tar.gz"},
    UNAME: {TOOLS, STAGE1, SEED_TOOLS, "coreutils-5.0.tar.gz"},
    TAR: {
        TOOLS,
        STAGE1,
        seed["BYACC"],
        seed["FILE_TOOLS"],
        SEED_TOOLS,
        BZIP,
        XZ_UTILS,
        "tar-1.12.tar.gz",
    },
    XZ_UTILS: {TOOLS, STAGE1, XZ_MINI, "xz-5.8.4.tar.xz"},
    JQ: {TOOLS, STAGE1, SEED_TOOLS, "jq-1.8.2.tar.gz"},
    FIND: {TOOLS, STAGE1, SEED_TOOLS, "findutils-4.2.33.tar.gz"},
    PATCH: {TOOLS, STAGE1, SEED_TOOLS, "patch-2.5.9.tar.gz"},
    NATIVE_TOOLS: {TOOLS, STAGE1, EXTRA, FIND, UNAME, JQ, PATCH, TAR, BZIP, XZ_UTILS},
    BINTOOLS: {TOOLS, STAGE1, AS, LD, NM},
    WRAPPER_ENV: {TOOLS, NATIVE_TOOLS, LOCALE},
    LD_WRAPPER: {*WRAPPERS, BINTOOLS},
    CC_WRAPPER: {*WRAPPERS, LD_WRAPPER, GCC46, SEED_TOOLS},
    NATIVE_ENV: {TOOLS, NATIVE_TOOLS, LOCALE, BINTOOLS, CC_WRAPPER},
    "darwin-seed-wrapper-check": {TOOLS, NATIVE_ENV, PREPARED},
    "which-2.23": {TOOLS, NATIVE_ENV, "which-2.23.tar.gz"},
    **file_tools("x86_64", COMPILER_RT, FILES),
    **file_tools("arm64", ARM_COMPILER_RT, ARM_FILES),
    BUNDLE: {*UNPACK_INPUTS, SIGN, LLVM, RUNTIMES, COMPILER_RT, PREPARED},
    BUNDLE_UNPACK: UNPACK_INPUTS,
    COMPILER_RT: INTEL_BUILD | CLANG,
    ARM_COMPILER_RT: ARM_BUILD | CLANG,
    ARM_SIGN: {*ARM_BUILD, *NATIVE_C, ARM_COMPILER_RT},
    ARM_BUNDLE: {
        *ARM_UNPACK_INPUTS,
        ARM_SIGN,
        ARM_LLVM,
        ARM_RUNTIMES,
        ARM_COMPILER_RT,
        PREPARED,
    },
    ARM_UNPACK: ARM_UNPACK_INPUTS,
    ARM_LLVM: {*ARM_BUILD, *CLANG, PYTHON, UNAME, ARM_COMPILER_RT, ARM_RUNTIMES},
    ARM_RUNTIMES: {*ARM_BUILD, *CLANG, PYTHON, UNAME, ARM_COMPILER_RT},
    RUNTIMES: {*INTEL_BUILD, *CLANG, PYTHON, UNAME, COMPILER_RT},
    LLVM: {*NATIVE, CMAKE, PYTHON, LLVM_SOURCE},
    LLVM_SOURCE: {TOOLS, STAGE1, SEED_TOOLS, LLVM_ARCHIVE},
    CMAKE: {*NATIVE, SEED_TOOLS, "cmake-4.1.6.tar.gz"},
    PYTHON: {*NATIVE, SEED_TOOLS, XZ_UTILS, "Python-3.11.18.tar.xz"},
    GCC10_SOURCE: {TOOLS, STAGE1, XZ_MINI, *GCC10_ARCHIVES},
    READER: {TOOLS, STAGE1, ZLIB, XZ},
    AS: {TOOLS, STAGE1, SEED_TOOLS, CCTOOLS},
    LD: {TOOLS, STAGE1},
    SIGN: {TOOLS, STAGE1},
    NM: {TOOLS, STAGE1, AS},
    LIBGCC: {
        TOOLS,
        STAGE1,
        AS,
        LD,
        NM,
        SEED_TOOLS,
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
        SEED_TOOLS,
        "darwin-stage0-cc",
        "darwin-stage0-gcc46-frontends",
    },
    GCC10: {TOOLS, STAGE1, AS, LD, NM, GCC46, GCC10_SOURCE, PREPARED, FIND, SEED_TOOLS},
    SDK: {TOOLS, STAGE1, READER, INSTALLER},
    PREPARED: {TOOLS, STAGE1, SDK, HEADERS, SEED_TOOLS},
    CXX_HEADERS: {TOOLS, STAGE1, READER, CXX_INSTALLER},
    ARM_CXX_HEADERS: {TOOLS, STAGE1, READER, ARM_CXX_INSTALLER, SEED_TOOLS},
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
        if SEED_TOOLS in parents:
            patcher = out(SEED_TOOLS) + "/bin/boot-patch"
            phases = ("buildCommand", "patchPhase", "postFixup", "BOOT_PATCH")
            words = (word for key in phases for word in attrs.get(key, "").split())
            check(
                any(word.removeprefix("BOOT_PATCH=") == patcher for word in words),
                f"{name} does not select the seed patcher",
            )
        if name == GCC10:
            check_gcc_inputs(files)
            files = [source for source in files if not source.is_dir()]
        for source in files:
            check(
                source.is_file() and b"\0" not in source.read_bytes(),
                f"unexpected binary {source}",
            )
        arm = ARM_SHELL in parents
        system = "aarch64-darwin" if arm else SYSTEM
        shell = ARM_SHELL if arm else {UNPACK: seed["BASH"], TOOLS: UNPACK}.get(name, TOOLS)
        check(
            drv["system"] == system and drv["builder"] == out(shell) + "/bin/bash",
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
            ARM_SHELL,
            bash_package("arm64"),
            bash_package("x86_64"),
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
        for tool in GNU_SOURCES:
            name = program(arch, tool)
            allowed = {"out"}
            if tool in USE_COREUTILS:
                allowed.add(out(program(arch, "coreutils")))
            check(set(env(name)["allowedReferences"].split()) == allowed, f"references for {name}")
        check(env(allocator(arch))["allowedReferences"] == "", f"references in {arch} allocator")
        programs = list(file_programs(arch))
        if arch == "arm64":
            programs.append(ARM_SIGN)
        for name in programs:
            check(
                env(name)["darwinArch"] == arch and env(name)["compilerRT"] == out(builtins),
                f"wrong {arch} C toolchain for {name}",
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
        "stage0FirstHostRequests": result["firstHostRequests"],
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
    # The reference is the stock platform tree without the six archives,
    # Metal library, its symlink and the two plug-ins listed in the SDK notes.
    check(
        nar_hash(prepared / "Platforms") == "sha256-1bHLKU/SdBHo7lnDqeIIcVCPRddjFJW44ONiiLZhPWs=",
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
        help="compare the seed tree with GCC, GMP, MPFR and MPC unpacked by bsdtar without libgo",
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
                == "sha256-dahqi/+IBzSp99psHAhztc3NhX9yqa84B3yYwJEuCF8=",
                "GCC 10 source tree differs",
            )
            report["gcc10SourceVerified"] = True
        print(json.dumps(report, indent=2))
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Darwin seed audit failed: {exc}")
