# Starting Nixpkgs on Intel Darwin with the seed tools

The [pinned Darwin stdenv](https://github.com/NixOS/nixpkgs/blob/932ad98504cf9f3a99eb737068769f8639afcdfa/pkgs/stdenv/darwin/default.nix)
normally starts by running Bash from `unpack.nar.xz` to extract
`bootstrap-tools.tar.xz`. This experiment supplies both inputs through
`config.replaceBootstrapFiles`. It stops before Nixpkgs rebuilds LLVM.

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
5. [C++ headers and stubs](libcxx.nix) come from another SDK. The
   [Darwin libcxx recipe](https://github.com/NixOS/nixpkgs/blob/932ad98504cf9f3a99eb737068769f8639afcdfa/pkgs/os-specific/darwin/by-name/li/libcxx/package.nix)
   reads only `usr/include/c++`, `libc++abi.tbd` and `libc++.1.tbd` from
   SDK 26.4. The signed 26.5 installer provides the same 1,687 files.
   A recursive output hash checks that subset against 26.4. No library
   implementation is included. A stub describes symbols for the linker.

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

Offline evaluation of the five outputs covers 76 derivations. Isolated
checks used previously built seed tools to activate the setup hooks,
unpack and patch sources, and prepare the SDK. The reader was tested
with Apple Clang, system zlib and the pinned XZ Embedded code. That
extraction matched the raw SDK hash. After normalizing the output path
in the setup hook, the prepared directory matched the signed Nixpkgs
cache record. For C++, the reader and seed copy commands reproduced
the subset from the [pinned SDK 26.4 tree](https://cache.nixos.org/g3f4qp97mlxbh3410i06hhp59d7rx427.narinfo).
A fresh run with TinyCC in the sandbox is still pending.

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

The original compiler wrapper check still uses Nixpkgs' toolchain.
Replacing it requires native object generation, assembly and linking,
the Clang resource headers, compiler runtime, C++ libraries and signing.
The archive's `as` script delegates to Clang's integrated assembler.
A GCC driver alone cannot fill that role.

[Inspecting the later stages](../darwin-stdenv/README.md) explains
where the full Intel stdenv would still look for native tools.
