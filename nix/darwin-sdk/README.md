# Starting Nixpkgs on Intel Darwin with the seed tools

The [pinned Darwin stdenv](https://github.com/NixOS/nixpkgs/blob/932ad98504cf9f3a99eb737068769f8639afcdfa/pkgs/stdenv/darwin/default.nix)
normally starts by running Bash from `unpack.nar.xz` to extract
`bootstrap-tools.tar.xz`. This experiment supplies both inputs through
`config.replaceBootstrapFiles`. This page covers the first C tools and SDK.

## What each stage contributes

1. [Stage 0](../darwin-seed.nix) runs the seed-built Bash and places
   selected programs beside the existing TinyCC driver. The driver
   uses its own headers and reads ELF archives. The first package runs
   the six bzip2 release comparisons.
2. [Stage 1](../darwin-seed-stage1.nix) selects the TinyCC driver explicitly
   and defers the SDK input. It compares the Nixpkgs response-file helper
   with the earlier M2 implementation and prepares zlib and XZ Embedded.
3. [SDK extraction](default.nix) starts with a separately pinned Apple
   installer. [The reader](unpack.c) uses zlib for the XAR directory.
   Each PBZX block expands into part of the same cpio stream. Only the
   SDK subtree is retained. The expected hash in Nixpkgs covers the
   extracted tree. The flat installer pin covers different bytes.
4. [SDK preparation](prepare.nix) adds the pinned CoreSymbolication
   headers and applies both Nixpkgs patches. It expands the package
   exclusions in one `rm` invocation. [Gawk](filter-stubs.awk) edits
   the two TAPI v4 files directly, avoiding the LLVM and jq round trip.
5. [Remove compiled code](remove-binaries.sh) from the prepared SDK.
   Repeat this step before the later Nixpkgs stages install their SDKs.
   The seed builds its own runtime libraries and links against Apple's
   text stubs.
6. [C++ headers and stubs](libcxx.nix) come from another SDK. The
   [Darwin libcxx recipe](https://github.com/NixOS/nixpkgs/blob/932ad98504cf9f3a99eb737068769f8639afcdfa/pkgs/os-specific/darwin/by-name/li/libcxx/package.nix)
   reads only `usr/include/c++`, `libc++abi.tbd` and `libc++.1.tbd` from
   SDK 26.4. The signed 26.5 installer provides the same 1,687 files.
   The [Apple silicon recipe](https://github.com/NixOS/nixpkgs/blob/dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0/pkgs/os-specific/darwin/by-name/li/libcxx/package.nix)
   takes the same three paths from 27.0. Apple now serves 27.3.
   Of 1,685 files, three differ. A [small patch](libcxx-27.patch)
   restores the two constraints on comparator types and the version
   numbers in both stubs. Nix checks each subset against the recursive
   hash of the original files.

## When to use the C++ stubs

Stage 1 links programs to [the libc++ built from LLVM sources](../native/runtimes.sh).
Keep that library on the search path while using the seed linker.
LLD 21 can read the SDK 26.4 C++ stub. It rejects `arm64e.x1` in the
27.0 stub even when the requested target is ordinary arm64.

From stage 2, the Apple silicon build can use the 27.0 stub with
ld64. The stub describes symbols for the linker. At run time dyld
loads the system libc++. We [checked both linkers](../../docs/STATUS.md#linking-with-the-seed-runtimes)
with the same C++ objects.

## What the SDK contains

Nixpkgs already excludes the old startup objects and a number of
libraries. Nine files containing compiled code remain in SDK 14.4.

* `usr/lib` contains `libkmod.a`, `libkmodc++.a`, `libl.a` and
  `libUpdateMetrics.a`.
* The macOS and iOS support trees each contain a copy of
  `libswiftAuthenticationServicesSwiftSDKOverlay.a`.
* `CoreImage.metallib` contains compiled GPU functions. Its `MTLB`
  header distinguishes it from Mach-O objects and text stubs.
* The EmailCore and SafariServices frameworks each contain a WebKit
  plug-in executable.

We compared the prepared platform tree to the original Nixpkgs layout
with NAR hash `sha256-4lYqC8qrGlA/h7IoKqjQwidNnOsyzqXA4ersRlqnhao=`.
Removing the nine files and the framework link to `CoreImage.metallib`
leaves 12,761 regular files and 4,827 symbolic links. All remaining
bytes, executable bits and link targets match.
The [audit](../../scripts/audit-darwin-seed.py) checks this smaller tree,
the normalized hook and the complete raw SDK against separate hashes.

Later SDKs include links to other packages. For example, `usr/bin/xcrun`
points to the program built from xcbuild. [Check the links](fix-links.sh)
after installation. A target inside the SDK can use a relative path.
A target elsewhere in the store must keep its package reference. Check
the whole chain so a missing `Versions/Current` breaks the build.
Reading each name and target together [saves thousands of processes](../../docs/PERFORMANCE.md#checking-the-sdk-links).

## Check the graph

From a checkout with the locked Nixpkgs sources available, run

```sh
scripts/audit-darwin-seed.py
```

The audit reuses the independent seed checks, then verifies the new
dependency edges, builders, downloads and initial search paths. The
derivation named `bootstrap-tools` must take exactly the seed unpacker
and the seed C compiler. A successful evaluation cannot tell whether
a compiler can link a particular program.

## Verification so far

The seed-built TinyCC compiled the reader in Nix. Its output reproduced
the raw SDK 14.4 hash. The prepared tree and setup hook passed the
independent comparison below. The C++ subset also matched the recursive
hash of the [SDK 26.4 files](https://cache.nixos.org/g3f4qp97mlxbh3410i06hhp59d7rx427.narinfo).
An existing fixed output can satisfy a request without re-extracting it.

## Run the experiment

The following commands start builds. On Apple silicon, install Rosetta
first. Keep signing enabled and use a fresh guard report. Use an empty
store for a cold run. Local outputs already in the store can be reused.

```sh
log=$(mktemp -d)
export NIX_MAX_JOBS=1 NIX_CORES=2
p=.#packages.x86_64-darwin
scripts/guard-build.py --report "$log/guard.tsv" -- \
    scripts/nix-bootstrap.sh --no-link --option substitute false \
        --option allow-import-from-derivation false \
        "$p.seed-bzip2" "$p.seed-response-params" \
        "$p.seed-sdk-source" "$p.seed-apple-sdk" "$p.seed-libcxx-headers"
source=$(nix eval --offline --raw "$p.seed-sdk-source.outPath")
sdk=$(nix eval --offline --raw "$p.seed-apple-sdk.outPath")
scripts/audit-darwin-seed.py --sdk "$source" "$sdk"
```

The last command checks the source tree, the prepared `Platforms` tree
and the setup hook. The hook embeds its own output path. Normalize only
that reference when comparing it with the published [SDK 14.4 record](https://cache.nixos.org/dn4hlwr9z12wvin66hwwis0i2am1ajnw.narinfo).
The comparison runs outside the derivation. The new SDK has a distinct
input-addressed output so Nix cannot satisfy it with the stock SDK.

## Trust boundary

The pinned installer supplies Apple headers, link stubs and binary
content. No installer code runs and no SDK directory is added to PATH.
The independent Intel stages still use [host programs](../stage0/host-tools.nix).
Nix, Darwin, dyld, libSystem and Rosetta on Apple silicon remain trusted.

The [next step](../darwin-stdenv/README.md) uses the seed C tools to
compile an assembler and linker. GCC can then turn its own assembly
into programs and build the first Clang.
