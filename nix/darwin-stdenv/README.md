# Where the Darwin stdenv still needs native tools

The [five early outputs](../darwin-sdk/README.md) stop at the C tools
and SDK. This directory asks a separate question. What would the rest
of the pinned Intel stdenv try to use if those outputs supplied its first
inputs?

From a checkout with the locked Nixpkgs sources available, run

```sh
scripts/audit-darwin-seed.py
scripts/inspect-darwin-stdenv.py
```

Both commands inspect derivations offline. Neither starts a builder.
The [second check](../../scripts/inspect-darwin-stdenv.py) compares the
[stock and adapted stages](default.nix), follows the first real compiler
wrapper to its SDK and response helper, and checks the sources of each
later SDK. It also checks that the final stdenv still forbids references
to the bootstrap tree.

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
resolved HTTPS URL. Other mirrors are not tried. An existing fixed
output in the store can satisfy a request without running any of these
steps. Use a clean store for a test of the builders themselves.

## What the comparison establishes

The locked stock stdenv has 505 build dependencies including itself.
The adapted graph has 594. Both cover seven stages. Of the 153 distinct
fixed outputs in the stock graph, 142 retain their path, hash and hash
mode. The other 11 supply the stock bootstrap files, SDK extractions,
cpio, pbzx and patchutils. Extra raw downloads are counted separately
from the prepared outputs.

The first native compiler is still missing. The stock recipe links a
directory as the Clang installation and expects to find `bin/clang`
there. It also constructs `as` by wrapping that same program. Links to
`ld`, resource headers and runtime libraries can succeed even if the
targets do not exist. The path report lists references visible in the
build commands. It cannot discover every program invoked by name.

The experiment exposes derivation paths under `lib.darwinSeedStages`.
The normal packages and wrapper tests continue to use their original
toolchain. A full build must still demonstrate native assembly, linking,
signing, runtime and C++ support, and a final output free of references
to the bootstrap tree. The native arm64 chain remains separate.
