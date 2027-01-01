# Bootstrapping Darwin from hex0

The first program reads pairs of hexadecimal digits and writes bytes.
Give it [its own listing](nix/hex0/hex0-amd64-darwin.hex0) and it
reproduces itself. Give it the listing for hex1 and the next assembler
can use labels. Each step adds enough machinery to build the next.

This repository follows [live-bootstrap](https://github.com/fosslinux/live-bootstrap)
and Nixpkgs' minimal bootstrap on macOS. Starting from a 4,096-byte
Intel hex0, we built the unpacker and tools that Nixpkgs uses to
start its Darwin build. The resulting Intel and Arm compilers built the
[ordinary GNU Hello package](docs/STATUS.md#gnu-hello-with-both-final-compilers).

On Apple silicon, Rosetta runs the early Intel programs. The first
Clang generates Arm code to build a native compiler and tools.
A separate path starts with an Arm hex0 and reaches M2-Planet.

| Build | Starting point | Endpoint |
| --- | --- | --- |
| [Shell](build.sh) | 4,096-byte Intel hex0 | GCC 10.5.0 C compiler and core libgcc |
| [Nix before stdenv](nix/stage0) | The same Intel seed | GCC 4.6.4 C and C++, Make, Bash, Coreutils, text and archive tools |
| [Nix with Nixpkgs](nix/packages.nix) | The Intel stages above | GCC 10, GCC 16.2.0, a rebuild with GCC 16 and a GNU Hello comparison |
| [Darwin stdenv](nix/darwin-stdenv) | The independent Intel stages and Apple SDK inputs | Final Nixpkgs compilers and GNU Hello for Intel and Arm |
| [Native Apple silicon](nix/stage0/aarch64) | 34,656-byte arm64 hex0 | M2-Planet and `expand-response-params` |

See the [verification log](docs/STATUS.md) for the revisions that passed
and [timings](docs/PERFORMANCE.md) for the cost of each compiler.
The default Nixpkgs build still uses its binary bootstrap tools and SDK.

## Build and run a C program

The shell build runs under macOS `/bin/sh` and builds its own assembler
and linker. Apple silicon needs Rosetta to run the Intel programs.
The log monitor below uses Python 3.

```sh
scripts/fetch-sources.sh
log=$(mktemp -d)
scripts/guard-build.py --report "$log/guard.tsv" -- \
    /bin/sh -c 'sh build.sh && scripts/gcc10-goal-test.sh'
```

The [goal test](scripts/gcc10-goal-test.sh) compiles and runs two
self-contained programs. One computes a Fibonacci number. The other
calls signed and unsigned 128-bit division. Both must return 7. The
second link map must name the two objects from our `libgcc.a`. Neither
program needs SDK headers or link stubs. Darwin still loads libSystem.
You can [repeat the test with just five files](docs/STATUS.md#running-the-shell-compiler-from-five-files)
from the build.

The driver creates `target/` and resets a previous marked build on a
fresh run. Set `TARGET` to choose another directory. Keep the same
setting for the goal test. A local archive mirror can be supplied as
`BOOT_TARBALL_DIR` to the fetch script. Use `scripts/fetch-sources.sh --verify`
to check the cache offline. After fetching, the shell build needs no network.
To time the build with access to Apple's developer tools blocked, see
[the restricted run](docs/PERFORMANCE.md#checking-for-developer-tool-dependencies).

For a smaller experiment, stop after GNU Make and resume at the next
entry in [steps/manifest](steps/manifest). A prefix selects the first
matching step. Resume only when earlier inputs still match.

```sh
export TARGET="$PWD/work/target-example"
log=$(mktemp -d)
BOOT_STOP_AFTER=45- scripts/guard-build.py --report "$log/make.tsv" -- sh build.sh
"$TARGET/bin/make" --version
BOOT_START_FROM=45b- scripts/guard-build.py --report "$log/rest.tsv" -- sh build.sh
scripts/gcc10-goal-test.sh
```

### Signing and measurement

Repeatedly launching unsigned programs has put heavy pressure on
`taskgated` on this Mac. A prior panic involved Mach voucher allocation.
Leave signing enabled. [Step 08b](steps/08b-macho-sign.sh) builds an
ad hoc signer, signs the early tools and leaves the seed unchanged.
Later links sign each new executable before publishing it.

[The monitor](scripts/guard-build.py) counts system-wide
`DetachedSignatures` lookups in the unified log. It stops its build
at 500 lookups in a rolling minute or 25,000 during the run. These are
precautionary limits. The log cannot measure available vouchers or
guarantee that a build is safe. Use a new report path for each run.
A stop exits with status 86. Inspect the last stage and the log before
resuming.

`BOOT_JOBS` defaults to two. `BOOT_MESCC_JOBS`, `BOOT_GCC46_JOBS` and
`BOOT_GCC10_JOBS` override individual phases. MesCC uses at most four
workers. Run `scripts/boot-metrics-report.sh` after a default build.
[Performance notes](docs/PERFORMANCE.md) explain the measurements.

## Follow the Intel chain

Read [the manifest](steps/manifest) alongside the short scripts in
[steps/](steps/). The second column groups steps into Nix derivations.

1. **From hex to C.** Hex1 and hex2 resolve labels. M0 expands macros
   in the [first C compiler](nix/M2libc/amd64/cc_amd64_darwin.M1).
   It compiles M2-Planet. The next tools include M1, a hex2 linker,
   a patcher and a SHA-256 reader.
2. **From C to Scheme and back.** M2-Planet builds Mes. Mes runs the
   Scheme compiler MesCC with Nyacc. MesCC compiles the C library and
   TinyCC. TinyCC recompiles itself until two consecutive generations
   agree.
3. **From objects to programs.** TinyCC emits ELF objects. The
   [converter](nix/bootstrap/elf64-to-m1.c) turns their relocations into
   labels. The [driver](nix/scripts/tinycc/tcc-darwin-cc.sh) selects
   archive members, combines code and data and links a Darwin executable.
4. **From Make to GCC.** TinyCC builds GNU Make. Together they build
   sed, grep, yacc and Gawk. GCC 4.6 still implements both language
   front ends in C. Its C++ compiler makes GCC 10 possible.

The paths diverge after the GCC 4.6 front ends. The shell build keeps
using ELF objects to build GCC 10. [TinyCC builds the Darwin tools](steps/56-darwin-tools.sh)
to assemble the [target runtime](steps/57-gcc10-libgcc.sh) and link
the final programs. The Darwin stdenv build switches to Mach-O earlier,
at GCC 4.6 libgcc. Both use the same cctools sources and the same
[linker](nix/macho/ld/main.c).

### Where the Darwin changes live

Keep an upstream release intact and put each source change in a unified
diff next to its recipe. For example, the two tar builds share the
[group lookup fix](nix/file-tools/group.patch). The first
[patcher](sources/tools/boot-patch.c) applies it before compilation.
Once GNU patch is available, Nixpkgs can append the
[Perl fix](nix/darwin-stdenv/perl-configure.patch) to its own patches.
The [first compiler](sources/stage0-posix/README.md#checking-the-ports)
has to build the patcher before it can check its own sources.

Keep new implementations in the tree as ordinary source files. The
[Mach-O linker](nix/macho/ld), [signer](sources/tools/macho-sign.c)
and [Darwin system calls for Mes](nix/mes-darwin/lib/darwin) are
examples. Build recipes still supply configuration, generated tables
and paths that depend on the output directory.

## Build with Nix

Enable the Nix command interface and flakes. The launchers request a
local Darwin sandbox for each invocation. See [the independent
graph](nix/stage0/README.md) for the exact host permissions and the
stages available without Nixpkgs.

```sh
scripts/audit-stage0.py gcc46
log=$(mktemp -d)
scripts/guard-build.py --report "$log/intel.tsv" -- \
    scripts/nix-stage0.sh gcc46 -L --max-jobs 1 --cores 4
```

On Apple silicon the native graph has its own entry point. The regular
flake packages still target Intel.

```sh
scripts/nix-stage0.sh --native expand-response-params -L
scripts/nix-bootstrap.sh .#checks.aarch64-darwin.native-wrapper
```

For the Intel Nixpkgs integration and the full compiler comparison, run

```sh
log=$(mktemp -d)
scripts/guard-build.py --report "$log/wrapper.tsv" -- \
    scripts/nix-bootstrap.sh .#checks.x86_64-darwin.native-wrapper
scripts/guard-build.py --report "$log/hello.tsv" -- \
    scripts/nix-bootstrap.sh .#gnu-hello-hash-comparison -L
```

[The comparison](nix/gnu-hello.nix) builds GNU Hello 2.12.3 with two
copies of GCC 16.2.0. GCC 10 builds the first compiler. That compiler
builds GMP, MPFR, MPC and ISL separately, then rebuilds itself using
those libraries. The two signed Hello binaries must agree byte for byte
and match the [verified hash](docs/STATUS.md#rebuilding-gcc-16-with-itself).
The default Nixpkgs GCC has its own baseline because its wrapper and
flags differ. The flake default is the second compiler, `gcc-latest-strict`.

### Build a Nixpkgs package with the seed-built stdenv

[The Darwin build](nix/darwin-stdenv/README.md) uses TinyCC to build
an assembler and linker for GCC's output. GCC builds the C++ tools needed
to compile Clang and LLD. This first Clang can generate either Intel
or Arm code. For Apple silicon it builds a native Clang, LLD, Bash and
GNU tools. Each payload has its own compiler-rt, libc++ and libunwind.

Inspect the [seed](nix/darwin-sdk/README.md) and the full Darwin build
plan without starting a builder.

```sh
scripts/audit-darwin-seed.py
scripts/inspect-darwin-stdenv.py
scripts/inspect-darwin-stdenv.py --system aarch64-darwin
```

Opt in with [`lib.darwinPackages`](nix/darwin-stdenv/README.md#using-the-final-package-set).
Choose `aarch64-darwin` for Apple silicon or `x86_64-darwin` for Intel.
To see how much work remains, ask Nix for a dry run.

```sh
system=aarch64-darwin
scripts/nix-bootstrap.sh --dry-run --offline --option substitute false \
    --option allow-import-from-derivation false ".#lib.darwinPackages.$system.hello"
```

The first build includes several compilers. See the
[timings](docs/PERFORMANCE.md) before starting.

```sh
log=$(mktemp -d)
scripts/guard-build.py --report "$log/guard.tsv" -- \
    scripts/nix-bootstrap.sh --out-link "$log/hello" --option substitute false \
    --option allow-import-from-derivation false ".#lib.darwinPackages.$system.hello"
"$log/hello/bin/hello"
```

## What remains trusted

* All paths depend on the machine, macOS kernel, dyld and system
  libraries. Intel programs need Rosetta on Apple silicon.
* The shell build and independent Intel Nix graph use Apple's shell
  and [selected utilities](nix/stage0/host-tools.nix). Archive extraction,
  sorting and some configure probes still depend on them. Nix and its
  evaluator are also trusted for Nix builds.
* The default Nixpkgs build uses its stdenv, SDK and binary utilities.
  The [wrapper experiment](nix/darwin-stage0.nix) exercises seed-built
  inputs in Nixpkgs' first compiler environment. Clang still compiles
  its test program. The seed-built Darwin stdenv keeps Apple headers
  and link stubs, including the SDK's target ABI declarations.
  [Individual packages](docs/STATUS.md#which-packages-use-the-new-bootstrap)
  can still request their own binary inputs.
* The [review policy](scripts/trust-policy.tsv) separates source
  translation from platform services. [The static audit](scripts/audit-bootstrap.sh)
  checks inputs and derivations. It cannot establish which program
  handled every source file at run time.

## Review and reproduce

* The [compiler archives](scripts/tarballs.txt), [cctools and other Darwin
  sources](nix/darwin-stdenv/sources.txt) and [additional Nix sources](nix/pins.txt)
  carry SHA-256 digests and origins. [The flake lock](flake.lock) pins
  Nixpkgs separately for Intel and Apple silicon. Early releases are
  chosen for the capabilities of the preceding compiler.
* [Stage0 source notes](sources/stage0-posix/README.md) record upstream
  revisions, Darwin changes and the C subset supported by M2-Planet.
* Run `nix develop .#checks --command scripts/check.sh` for formatting,
  lint and focused regressions. Set `TARGET` to a populated Intel build
  to exercise its tools. Run `scripts/audit-bootstrap.sh` for the
  provenance report. Its `patches.sha256` lists local diffs once each.
  Check them from the repository root with `shasum -c`. The audit lists
  removed host commands separately from possible calls in the build.
* `scripts/package-source.py --output source.tar.gz` exports the committed
  tree with its relative symlinks. Fetch the archives in the extracted
  tree. The package excludes local builds, mirrors and untracked files.
* [Earlier reviews](docs/BOOTSTRAP-REVIEW.md), [build history](docs/HISTORY.md)
  and [working notes](todos.md) record the revisions they describe.
