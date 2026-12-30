# Reconstructed proposal-final

> This reconstruction records the November 2026 proposal. See
> [the verification log](STATUS.md) for later runs.

## Base and preserved work

The remote has no `master` branch. `proposal-final` is based on `origin/main`
at `0d32bd4dd5df3210845f13030d23b62b54f059a7`, the upstream default at fetch time.
The previous detached proposal is `f86aedce0ec34c8b3a5152d00f979eac6990039c`.
The old review worktree's staged tree exactly matches proposal commit `a25ca8d`.
Neither old worktree was changed or removed.

This reconstruction retains all upstream shell fixes: fail-closed complete core
libgcc builds, shared GCC settings, runtime helper link-map tests, reliable
TinyCC wrapper staging, sparse catm padding, corrected Mach-O extents, opt-in
signing, RSS metrics, and the published October signed/unsigned measurements.
Historical results are not fresh validation of this reconstructed branch.

## Integrated proposal fixes

- Native Git hex1/hex2 source blobs, rather than LFS pointers that Nix's Git
  fetcher cannot materialize.
- Coreutils patch dependency context, installed executable modes and smoke test.
- GCC 4.6 backend reuse disabled by default; retained generator/generated-source
  boundaries remain disclosed. Finalized C++ artifacts are retained for audit.
- Modern GCC build-preprocessor propagation and backtrace-stub sysroot fix.
- Bootstrap/strict Hello equality plus separate policy-specific reference hash.
- Nix-side signed private tool copies and corrected ELF converter LINKEDIT
  layout. The old proposal's uncommitted sibling `ranlib` fix is included.
- Provenance/audit and controlled benchmark tools. Review timings coexist with
  the upstream metrics and measure its signing wrapper, not a bypass path.
- Shell timing campaigns clear partial-build/toolchain overrides, include signing
  helpers in their input manifest, and reject low disk space before resetting
  their dedicated target. Traversal in the target path is rejected.

## Source archive repair

`~/Downloads/darwin-bootstrap 2.tar.gz` had no source changes compared with
`darwin-bootstrap.tar.gz`: it only added 96 local Pi task files (70,007 bytes).
Both omitted all 63 tracked symlinks, including step 01's source input, while
including local test executables, objects and header-cache stamps.

`scripts/package-source.py` instead exports a named commit with Git, validates
all tracked entries, preserves relative symlinks and executable modes, rejects
LFS pointers and missing/escaping symlink targets, and publishes a deterministic
archive under one versioned directory. Its JSON sidecar records revision,
SHA-256, file count and symlink count. It never overwrites an existing release.
It is a source release, not an offline bundle: upstream tarballs must be fetched
and hash-verified after extraction. The old Downloads files are left untouched.

## Full shell result at `e2e-rework` (2026-11-24)

A fresh export of `7720f06d61d3f212f20b8dbe2d93e77c72bdf44f` ran on stock
macOS 26.5.2 with Rosetta, signing enabled, and stub libgcc forbidden. All
**64 steps passed**, including GCC 10 `all-gcc`, which had failed before the
formatter prefix fix. Recursion and signed/unsigned 128-bit division returned
7, with link-map provenance from the 134-member core `libgcc.a`. Both GCC 10
binaries passed strict signature checks. The seed-built TinyCC formatter
matched its fixture byte for byte, and the archived source did not drift.

Build wall time was 29,507.15 seconds (8h11m47s), a correctness observation,
not a benchmark. See the [verification record](verification/e2e-rework-shell-2026-11-24.json).
This does not verify the strict Nix GCC 4.6 C++/GCC 15/Hello path or a full
GCC bootstrap under xnulinux.

## Earlier full shell result (2026-11-19)

The reconstructed **shell track passed all 64 steps** from a fresh exported
source tree at `132ae81b92565dfefc2a328eb8fcd952589dcd7d`. The from-seed GCC 10
compiled and ran both the recursion and signed/unsigned 128-bit division goals
(return code 7). Link maps proved the division helpers came from the bootstrap
core `libgcc.a`, which contains 134 members. GCC 10 `cc1` and `xgcc` passed strict
signature verification. All committed file contents, modes and symlink targets
were unchanged after the build.

The run used `BOOT_SIGN_EXECUTABLES=1`, `BOOT_ALLOW_STUB_LIBGCC=0`, a fresh target,
and a restricted tool PATH. Wall time was 33,811.79 seconds (9h23m32s); this is a
correctness observation, **not** a controlled performance sample. Target
assembler/linker and runtime-stub boundaries remain as documented. The goal
links emitted deployment-version warnings, but both executions and archive
provenance checks passed.

Machine-readable evidence:
[verification/proposal-final-shell-2026-11-19.json](verification/proposal-final-shell-2026-11-19.json).
Full logs, per-stage timings, source archive, manifests and the target remain at
`/private/tmp/darwin-proposal-full-3_h8zbbz/`.

**Nix Coreutils and GCC 4.6 libgcc now pass their focused gates; GCC 4.6 C++,
GCC 15 and Hello remain pending.** A passing shell GCC 10 build does not validate
those separately wired derivations.

### Nix sandbox startup correction (2026-11-19)

The first full Nix attempt at `0c86746` enabled sandboxing explicitly (the
host's default was `sandbox = false`). It stopped before translation: dyld
could not load `libSystem.B.dylib` for the raw seed under Rosetta. Adding only
an explicit `libSystem` dependency did not resolve the host sandbox startup
problem, and allowing the Cryptex dyld directory alone did not resolve it.

The first passing startup tests used the extra sandbox paths
`/Library/Apple/usr/libexec/oah` and `/private/var/db/oah`: Rosetta's runtime and
AOT cache. With these per-command paths and `sandbox = true`, raw hex0, hex0,
hex1 and hex2-0 initially built and passed deterministic rebuild checks. Later
rebuild controls exposed that the legacy runtime is a symlink into
`/usr/libexec/rosetta`; adding that canonical directory let the known wrapper
rebuild and the real signing smoke pass. Those checks initially passed with the three Rosetta paths; later cold startup
controls required the additional logical/canonical dyld-cache aliases described
below. No broad `/Library` permission is needed. Both raw seed
architectures now declare their existing `libSystem` dependency explicitly;
neither seed bytes nor expected output hashes changed. Regression coverage was
added for this declaration. These startup checks do not complete the full Nix
compiler/Hello gate.

Failed attempts and the passing sandbox startup/rebuild logs are retained in
`/private/tmp/darwin-proposal-nix-uc31C7/`.

### Explicit platform orchestration dependencies

The sandboxed chain reached the seed-derived ELF converter and stopped on
`/usr/bin/truncate`. That file-size operation now uses the stdenv's pinned
`truncate` instead. The high-fanout GCC wrappers retain their Apple-signed file
utilities to avoid the previously observed unsigned-execution storm; seven GCC
derivations now declare the exact eight file/signature executables through
`__impureHostDeps`, using `nix/scripts/darwin/orchestration-host-deps.nix`.
The caller appends only those paths to the existing allowed-impure-host-deps
list. No host compiler, assembler or source transformer is added. The signing
setup also pins `CODESIGN_ALLOCATE` to the selected cctools input, avoiding host
Xcode discovery.

An actual smoke derivation ran the complete private-tool signing setup,
executed the signed Bash copy, and checked cp/chmod/mkdir/rm/ln/readlink/mktemp
and strict codesign verification with `sandbox = true`. The seed-derived ELF
converter then built successfully in the same strict sandbox. A custom sandbox
profile was tried during diagnosis but rejected by strict Nix; the final code
uses ordinary declared host dependencies, not relaxed sandboxing. The initial
baseline failures and the canonical-path control success are retained in the
same evidence directory. These focused checks do not complete the remaining
GCC 15/Hello build.

### Preserve multi-call tool basenames

The sandboxed chain at `cd712c9` reached GCC 4.6's GMP build. Relocating
cctools `ranlib` to `cctools-ranlib` made it select libtool mode through
`argv[0]`, so GMP's archive-indexing command failed with "no output file
specified". A direct control on the preserved chain-built GMP archive
reproduced the failure for the prefixed name and succeeded for `ranlib`.

Signed tool copies now live under private `cctools/` and `signing/` directories
with their original basenames. This also preserves the codesign/sigtool
multi-call entry points. `ar` and its internally discovered `ranlib` are exact
siblings, `CODESIGN_ALLOCATE` points to the signed allocator, and the private
cctools directory is on PATH for configure probes using bare tool names.

All **50 maintainer tests** passed. An actual strict-sandbox smoke signed and
verified the copied tools, compiled an ELF member with the already seed-built
TinyCC, archived/indexed it with the relocated tools, then linked and executed
a program through that archive. The ELF archive's empty native Mach-O table of
contents is expected; the TinyCC link path scans the ELF members itself. This
focused test passed; the full GCC 4.6 and GCC 15/Hello rebuild is still pending.
The smoke and failed full-attempt logs remain in the Nix evidence directory.

### Logical dyld-cache alias metadata

The next attempt's raw-seed reproducibility preflight failed before the compiler
retry. Three controls with the canonical Rosetta paths and three controls with
the canonical dyld-cache directory additionally allowed all failed. Nix's
`--debug` profile showed that `/System/Cryptexes` and its logical-path ancestors
were absent, despite data access to the cache under `/System/Volumes/Preboot`.
A direct sandbox-profile control reproduced the abort; permitting metadata for
those logical ancestors let the seed execute.

The invocation now includes **both**
`/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld` and
`/System/Cryptexes/OS/System/Library/dyld`. This makes Nix generate the needed
ancestor metadata rules without a custom profile or relaxed sandbox. With
these paths, **three consecutive raw-seed and hex0 wrapper deterministic
rebuild controls passed**. The generated rules and every pass/failure are
retained in `logical-dyld-alias-*.log` and the matching JSON results under the
Nix evidence directory. The machine-readable record is
[verification/nix-sandbox-runtime-2026-11-19.json](verification/nix-sandbox-runtime-2026-11-19.json).
These are startup/reproducibility checks, not completion of the full compiler
chain.

### Selected script interpreters and the next compiler retry

At `116e59d`, the full strict-sandbox attempt passed the seed reproducibility
preflight, built Coreutils and the GCC 4.6 C compiler, then stopped before
`libgcc.sh` ran: its `/usr/bin/env` shebang interpreter was not admitted.
The six later GCC entry scripts now run through the builder's selected `$BASH`;
generated Bash wrappers pin that same interpreter, while trivial POSIX guard
scripts use the already-admitted `/bin/sh`. No new host executable is allowed.
Five additional regression checks cover the entrypoints, generated headers and
actual wrapper-generation functions; **55 maintainer tests passed**, along
with shell syntax checks and evaluation of the modified libgcc derivation.

The installed Coreutils output has **61 executable programs**, and its installed
`echo` passed. The independent `md5sum` smoke **failed**: hexadecimal output
loses zero padding. A successful derivation is therefore not yet a passing
Coreutils functional gate. This defect and the compiler retry remain open.
Evidence is retained in `attempt-1pw7ceg7/` under the Nix evidence directory.

### Radix-format padding and installed digest gates

The padding defect was in the shared `tinycc-sysv-libc.c`, not the MD5
algorithm. Its octal/hexadecimal branches added `tmp_pos` to a function result
while that function also updated `tmp_pos`; the calculated length depended on
operand-evaluation order. Reading the final `tmp_pos` after the append fixes the
length without changing the digest algorithm or adding a host implementation.

The existing from-seed TinyCC compiled isolated copies of **both** the old and
fixed formatter: the old copy reproduced the bad padding, and the fixed copy
matched `00 0c 000c 000C 0014 014 0XC`. The new runtime fixture also failed
against the old installed runtime, showing the gate detects the defect.
**57 maintainer tests passed**. The TinyCC derivation now compiles/runs that
fixture; the Coreutils derivation now compares installed `md5sum` output with
RFC 1321 empty-input and `abc` vectors. **Both rebuilt runtime gates passed**
in the strict-sandbox run at `76d7078`. Its 61 installed Coreutils programs are
executable; installed `echo` and an independent Python-reference `md5sum`
fixture also passed. See
[verification/nix-coreutils-2026-11-19.json](verification/nix-coreutils-2026-11-19.json).

The formatter is shared through `sources/bootstrap-c/tinycc-sysv-libc.c`.
The original `132ae81b` shell success did not cover that change. The later
full shell run at `7720f06` covers both formatter fixes. Focused logs and
binaries are retained in
`formatter-controls-8xwj9zvv/` under the Nix evidence directory.

### Libgcc's prepared-header boundary

The same `76d7078` attempt reached the real libgcc configure probes, confirming
the entry-script interpreter fix. It then failed because raw `cc1` consulted
ambient `/usr/local/include` and `/Library/Frameworks`, which the strict sandbox
does not admit. The libgcc wrapper now defaults to `-nostdinc` while preserving
the caller's explicit `-isystem` prepared-header directories. No ambient host
header directory is added to the sandbox. Regression coverage exercises both
preprocessing and assembly modes and checks the forwarded include arguments.
The strict-sandbox retry at `b5274c8` **passed**: the 78-member libgcc archive
built, and the independent installed Coreutils checks passed again. All **58
maintainer tests passed** before that retry. See
[verification/nix-libgcc-2026-11-19.json](verification/nix-libgcc-2026-11-19.json).
This focused archive build does not establish the downstream Nix C++/GCC
15/Hello gates, which remain pending.

### Retained signed-tool paths

The full Nix retry at `df66334` built the GCC 4.6 bootstrap driver and reached
the C++ checkpoint. Its first prerequisite Makefile still recorded
`SHELL = /nix/var/nix/builds/.../.darwin-signed-build-tools/bash` from the
already-deleted all-gcc producer directory, so GNU Make stopped with error 127.
The producer now places its private signed tools under
`$out/share/darwin-bootstrap/signed-build-tools` before configure records their
paths. This retains the same selected orchestration tools and signed TinyCC
wrapper, not an alternative source compiler. Basenames and sibling layout stay
unchanged. Other helper callers retain their build-local default unless they
explicitly select an output path. At `4ab19e6`, **60 maintainer tests passed**;
the isolated producer/consumer build and deterministic consumer rebuild also
passed after confirming the producer directory was removed. The full retry got
past the prerequisite archive rebuilds into the C++ compiler build, but was
intentionally cancelled after the separate shell run exposed the shared formatter
regression below. Neither the C++ checkpoint nor the later Hello gates completed.

### Prefix-padding regression and generator replay

The fresh shell archive at `df66334` passed **63 of 64 steps**, then stopped in
step 55 compiling GCC 10's generated `insn-opinit.c`. The earlier length fix
exposed a second formatter defect: `%#08x` put padding **before** `0x`, emitting
invalid literals such as `00x10f10`. The archived source had no content, mode or
symlink drift. This is a failed fresh verification, not a replacement for the
older full success recorded above.

The formatter now emits any sign or `0x`/`0X` prefix before zero padding, and
suppresses the alternate hexadecimal prefix for zero as required. The expanded
runtime fixture exercises `printf`, `fprintf`, `vfprintf` and `snprintf`, including
GCC `genopinit`'s exact `%#08x` case. Both old and fixed helpers were compiled by
the existing seed compiler and compared with a native runtime reference across
**640 cases**: the old helper differed in **46**, the fixed helper in **zero**.
The actual failing `genopinit` was then relinked against the corrected library;
its regenerated source compiled successfully with the existing seed-built GCC
4.6 C++ compiler. Original failed-build objects were not modified. **61 maintainer
tests passed**. These are focused replay checks, not a full clean bootstrap.

See [verification/formatter-prefix-controls-2026-11-19.json](verification/formatter-prefix-controls-2026-11-19.json).
The fresh shell rerun at `7720f06` passed after this fix; the full strict Nix
rerun is still pending. The formatter checks do not establish general libc
conformance: integer precision,
plus/space sign flags and floating-point formatting remain outside this matrix.

## Earlier integration verification and limits

Verified source revision: `46a223376502ef7cf779dc31a5b448ccca6c32eb`.
The machine-readable record is
[verification/proposal-final-2026-11-18.json](verification/proposal-final-2026-11-18.json).

- All **47 maintainer regression tests** passed, including source packaging,
  timing/signing failure propagation, target traversal and low-disk preservation.
- Shell syntax and modified Nix expression parsing passed.
- Static committed-source audit: **zero hard failures**, 64 shell stages and
  73 evaluated Nix stages. The 83 host-tool and 74 semantic-transform matches
  are triage candidates, not proof of absence of trust-boundary violations.
- A clean source archive preserved **all 63 symlinks**. Both unsigned and signed
  builds from its extracted source passed all **15 steps through boot-patch**.
  Strict signatures passed on all 14 downstream tools; their `__text` sections
  are identical between variants, and the seed bytes are unchanged.
- `hex0`, `hex1` and `hex2-0` built from the committed Git flake and passed
  `nix build --rebuild` determinism checks. This exercises the native Git source
  fix without relying on materialized worktree/LFS state.
- `nix flake check --no-build --all-systems` passed **evaluation only**.
- Upstream shell stages, GCC 10 helpers, signing helpers and October benchmark
  evidence were checked byte-for-byte unchanged against the upstream base.

Raw build/audit/timing logs and both early output trees are retained at
`/private/tmp/darwin-proposal-rebuild.5RwK8T/`. These are correctness smoke
builds, not controlled performance measurements.

Disk space initially blocked full rebuilds: the APFS container had approximately
8.6 GiB free at integration start and 5.8 GiB after early validation. Subsequent
operator-authorized model-cache cleanup and removal of ZHF evidence GC roots
made 101 GiB available before the full shell run; approximately 84 GiB remained
after it. The signed/unsigned shell harness requires at least 25 GiB free. No
unrelated data is deleted automatically to make room for builds.

The project still has the host semantic-transformation and runtime-stub trust
boundaries catalogued in [BOOTSTRAP-REVIEW.md](BOOTSTRAP-REVIEW.md). Integrating
this proposal does not remove those boundaries or establish a faithful
"4 KiB plus text" bootstrap. Full C/C++ correctness and five-sample performance
claims require the documented rebuilds and evidence review; unit tests alone
cannot establish them.

### Remaining validation

Allow substantial space for retained GCC checkpoints and linker scratch data.
The single signed shell correctness run above is complete. To repeat it under
the controlled harness or add a signed/unsigned comparison, use an otherwise
idle host:

```sh
# One correctness run with per-stage evidence and a retained target:
RUNS=1 MAX_ATTEMPTS=3 KEEP_TARGET=1 ./scripts/time-shell-e2e.sh
# Or a retained unsigned/signed pair (minimum 25 GiB free):
sh scripts/bench-shell-e2e.sh /private/tmp/darwin-proposal-full-pair

# Rebuild the corrected installed utilities, no-reuse C++ checkpoint and tip:
platform_tools=$(nix eval --raw --file nix/scripts/darwin/orchestration-host-deps.nix \
  --apply 'builtins.concatStringsSep " "')
allowed="$(nix config show allowed-impure-host-deps) $platform_tools"
nix build --no-link --option sandbox true --option allowed-impure-host-deps "$allowed" \
  --extra-sandbox-paths '/Library/Apple/usr/libexec/oah /usr/libexec/rosetta /private/var/db/oah /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld /System/Cryptexes/OS/System/Library/dyld' \
  .#coreutils-boot .#gcc46-cxx .#gnu-hello-hash-comparison
```

The Nix targets above include the expensive from-seed compiler dependencies;
these have **not** been rebuilt on this branch yet. After success, collect GCC
provenance as described in the README, and run the five-sample suites before
making timing claims. Host semantic transformations and runtime stubs remain
separate implementation work, not merely missing test runs.
