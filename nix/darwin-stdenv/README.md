# Starting the Darwin stdenv with Clang built from source

Nixpkgs takes two [bootstrap files](../native/bootstrap-files.nix).
The first provides Bash and an unpack script. The second provides a
directory of tools. We can supply the directory directly because Nix
already knows where every program lives.

## Getting to Clang

1. [The C environment](../darwin-sdk/README.md) starts with the Intel
   hex0 seed. It supplies TinyCC, Bash, Make, archive tools and a prepared
   SDK. TinyCC can build the GCC 4.6 front ends. They write assembly.
2. [Build the x86 assembler](../macho/assembler.nix) directly from Apple's
   cctools sources. The usual driver would call Clang. The [first
   linker](../macho/ld/main.c) selects archive members, lays out sections,
   applies relocations and writes a signed Mach-O image. Its object reader
   also supplies [nm](../macho/nm.nix).
3. [GCC 4.6](../macho/gcc46.nix) can now build libgcc and libstdc++.
   A test calls a function in CoreFoundation through an SDK stub. The stub
   identifies the library and its exports. Darwin loads the implementation.
4. [GCC 10](../macho/gcc10.nix) adds the C++17 and POSIX thread support
   needed by LLVM. [Python and CMake](../native/default.nix) prepare
   the build. GCC compiles [Clang, LLD and the binary tools](../native/llvm.sh).
5. Clang's integrated assembler and LLD take over. Build the [compiler
   builtins and profiling archives](../native/compiler-rt.sh), then
   [libunwind, libc++abi and libc++](../native/runtimes.sh). The ABI objects
   go into libc++. A test catches an exception thrown from a separate
   library on another thread.
6. [Install the tools](../native/bundle.sh) and pass them to the [same
   Darwin stages](default.nix) as the pinned Nixpkgs. Nixpkgs builds
   its response-file helper with the new Clang and wraps the compiler.

## Run one step at a time

On Apple silicon these targets use Rosetta. The arm64 seed has a separate
build. Start with the two offline checks. Neither starts a builder.

```sh
scripts/audit-darwin-seed.py
scripts/inspect-darwin-stdenv.py
```

Use the guard for builds. Keep signing enabled. The guard counts
system-wide detached-signature lookups. It cannot count available Mach
vouchers. The [timing notes](../../docs/PERFORMANCE.md) explain the limits
of that measurement.

```sh
export NIX_MAX_JOBS=1 NIX_CORES=4
log=$(mktemp -d)
build_seed() {
    scripts/guard-build.py --report "$log/$1.tsv" -- \
        scripts/nix-bootstrap.sh --no-link --option substitute false \
        --option allow-import-from-derivation false -L \
        ".#packages.x86_64-darwin.seed-$1"
}
build_seed gcc46
build_seed gcc10
build_seed bootstrap-tools
build_seed stage1-stdenv
build_seed stage1-check
build_seed stage1-hello
build_seed darwin-stdenv
```

Each command includes its prerequisites. The last one asks for the full
Darwin stdenv, including Nixpkgs' later compiler rebuilds. The earlier
commands give narrower checkpoints when diagnosing a failure. See the
[verification record](../../docs/STATUS.md) for what has run.

## Following a source

Consider the first build of LLVM. The stock fetcher runs curl from the
binary bundle. Nixpkgs pins the unpacked source tree. A Git archive can
change its compression without changing that tree.

1. [The manifest](sources.txt) records the downloaded bytes, preparation
   step and URL for each archive or patch. The [fetcher](fetch.nix) asks
   Nix to check those bytes before the seed tools read them.
2. Seed gzip and tar remove the outer directory. The [USTAR patch](../file-tools/ustar.patch)
   joins directory prefixes to member names, including names that fill
   all 100 bytes. For the six patches, [Gawk](patch.awk) selects the
   files and strips Git metadata. One update removed the locale tools,
   so that patch is reversed.
3. Nix checks the result against the original Nixpkgs output hash.
   If an archive is recompressed, update its transport hash only after
   verifying that the final tree still matches.

Simple downloads already carry their byte hash. These use the first
resolved HTTPS URL, except for the two GNU config scripts. Those come
from the same Git revision on a mirror. Nix reuses fixed outputs
already in the store. Use a clean store to test each builder.

## What the comparison establishes

The locked stock stdenv has 505 build dependencies including itself.
The adapted graph has 638. Both cover seven stages. Of the 153 distinct
fixed outputs in the stock graph, 142 retain their path, hash and hash
mode. The other 11 supply the stock bootstrap files, SDK extractions,
cpio, pbzx and patchutils. Extra raw downloads are counted separately
from the prepared outputs.

The [comparison](../../scripts/inspect-darwin-stdenv.py) distinguishes
the first TinyCC environment from the later Clang environment by their
inputs. It follows the first wrapper to Clang, the SDK and the response
helper. It rejects both stock bootstrap URLs and checks that the final
stdenv still forbids references to the bootstrap tools. These checks run
on the plan. A successful build must also pass the runtime tests and
Nixpkgs' checks on the final output closure.

The host kernel, dyld, libSystem, Nix and the [early host
utilities](../stage0/host-tools.nix) remain trusted. The SDK comes from
Apple. The normal flake packages and compiler wrapper tests still use
their original toolchain.
