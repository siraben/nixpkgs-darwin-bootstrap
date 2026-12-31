# Darwin bootstrap verification

## 31 December 2026

### Rebuilding the Darwin ports

The first compiler needs the Darwin sources before it can build a
patcher. At `ea3a5a1`, [step 16](../scripts/replay-ports.sh) undid
the [early patches](../nix/patches/stage0) and recovered all 17 files
from the pinned upstream revisions. Each file passed its SHA-256 check.
Applying the patches again reproduced the checked-in sources byte for
byte. The next M2-Planet was built from that result.

### Comparing the shell and Nix compilers

With the shell at `74df275` and Nix at `bc4f80e`, all 33 entries in
the TinyCC tool directory and the generated `tcc.M1` matched byte for
byte. The [GCC 4.6 drivers](../scripts/build-gcc46.sh) used to record
the build directory in their configure command. After removing an unused
sysroot option, `xgcc`, `g++`, `cc1` and `cc1plus` were identical across
the two builds. All four signatures verified in each build.

Of 643 files retained for GCC, four differed. A disabled linker plugin
had different settings in `auto-host.h` and `collect2.o`. The generated
`stdio.h` comment and `libgcc.mvars` flags named different directories.
The shell then built ELF runtime objects and Nix built Mach-O objects.

### Using the Nixpkgs wrappers

At `920b1f2` the [wrapper test](../nix/macho/native-stdenv.nix) compiled
a file with spaces in its name through a response file. The wrapped
linker produced a program that returned 42. [GNU Which](../nix/macho/which.nix)
found the wrapped `cc` and itself on a two-directory search path.
Both executables passed signature checks and linked only to libSystem.
Nix verified 52 locally built outputs and 57 fixed outputs for this test
and its prerequisites.

### Compiling and linking without the developer tools

At `da0b97d`, the [restricted shell build](PERFORMANCE.md#checking-for-developer-tool-dependencies)
completed all 59 steps. TinyCC built `as`, `ld` and `nm`. Each matched
its Nix counterpart byte for byte. GCC 10 then built 120 objects for
`libgcc.a`. All 137 external definitions matched the earlier build
using Apple's tools. Both C programs returned 7. The link map traced
the signed and unsigned 128-bit divisions to the new archive.

Leaving debug information out of these 120 objects reduced the archive
from 581,506 to 157,842 bytes with the same assembler. The remaining
sections and relocations were identical. This check covers the arithmetic
helpers used by the shell build. The Nix stages build the C++ runtime
and unwinder separately.

### Repeating the first Bash build

The first Bash now unpacks its sources with the bootstrap gzip and tar.
Its [recipe](../nix/bash/default.nix) requests five host paths, down
from 44. Building [the archive tools](../nix/file-tools/default.nix)
still needs the host tar. That recipe requests six paths, down from 22.

Bash used to measure how much data a writer could put in a pipe before
the reader exited. Rebuilding with zero and 65,536 bytes reproduced
the two different executables we had seen. With [Bash's 512-byte
fallback](../nix/bash/pipe-size.patch), Nix built the first Bash with
four jobs and reproduced it with one at `da86489`. The signature
verified and the shell had no store references. Here-documents of
1, 511, 512, 513 and 65,536 bytes all gave back the original line.

### Source inputs

The [store audit](../scripts/inspect-darwin-stdenv.py) at `5e245e7`
verified 188 downloads for the Intel stdenv and 190 for Arm. The two
builds shared 139 files. Including the final GNU Hello clients brought
the total to 254 distinct downloads. Stage 1 fetched Hello separately.
Checking all 11 steps in the [handoff plan](../scripts/darwin-stdenv-stages.txt)
covered 202 downloads on Intel and 204 on Arm. All 255 distinct files
matched their pinned SHA-256 and passed `nix store verify`.

## 30 December 2026

### Signing and repeating the Intel tools

The [first TinyCC helper](../scripts/build-tinycc-tools.sh), `m1-split`,
runs while the other five helpers are being built. All six run their
tests before installation. Signing each helper immediately after linking
preserved all 61 regular files in `tinycc-tools` byte for byte. Darwin
verified the six signatures. The monitor recorded zero detached-signature
lookups during the 40-second build at `344fc25`.

At `3a13424`, Nix built the GCC 4.6 front ends with four jobs and
reproduced the result with three. GCC includes its link command in a
checksum. Using the [driver's name](../scripts/gcc-elf-tools.sh) keeps
the temporary output directory out of that command. Keeping just the
files needed by the later compilers and the provenance check reduced
`gcc46-all-gcc` from 2,940 regular files to 643. The Nix archive of the
whole stage shrank from 689,547,944 to 634,567,752 bytes.

### Two routes to the native Arm compiler

The [Arm and Intel seeds](../nix/stage0/README.md#apple-silicon) produced
byte-identical Arm executables for M2-Planet, `return42` and
`expand-response-params`. All six signatures verified. Each copy of
`return42` returned 42 plus the number of extra arguments. Both response
helpers preserved empty arguments and quoted spaces in nested files.
This route stops at the wrapper helper. The Darwin stdenv below starts
with the Intel compiler chain.

### Darwin bootstrap files

The [replacement](../nix/darwin-stdenv/README.md) has two independent
checks. The graph audit looks for either stock binary download. The
build checks the actual compilers, library paths and programs. A graph
can pass before its last compiler has been built.

* **From the Intel seed.** Nix built the file tools and Bash, prepared
  SDK 14.4, and produced GCC 4.6.4 with the Mach-O assembler and linker.
  The compiler built GNU Which through Nixpkgs' wrappers. GCC 4.6 then
  built GCC 10.5.0 and libstdc++. The [C++17 test](../nix/macho/check-threads.sh)
  started a thread, waited for its result and checked the filesystem.
  With the filtered SDK, this GCC also built Python 3.11.18 and
  CMake 4.1.6. A separate test ran two threads, initialized a value
  once and observed both thread-local destructors.
* **Checking the Intel store.** Nix verified the contents of all 90
  outputs through GCC 10. All 34 ordinary builds recorded the expected
  derivation. Six source archives and the fixed hex0 output had a
  different producing derivation. Rebuilding those seven with the
  selected recipes reproduced the stored bytes.
* **Replaying the archive tools.** A fresh seed at `e6265bc` built
  [gzip, tar, cmp and diff](../nix/file-tools/build.sh). Nix reproduced
  the output byte for byte. The four signed tools recovered the same
  binary file from a USTAR archive with a 106-byte path and a PAX
  archive with a 149-byte path. The latter also preserved a symlink
  to that file. The [source audit](../scripts/audit-darwin-seed.py)
  matched the GCC 10 tree against the independent bsdtar extraction
  and verified both the raw and filtered SDK.
* **Repeating the early builds.** The first tools from two freshly
  named seeds differed only in the link to hex0. Nix reproduced
  the assembler, linker and symbol reader. After leaving the Make
  logs in the build directory, it also reproduced the GCC 4.6 compiler
  and its runtime libraries with a different job count.
* **First Clang built entirely in Nix.** GCC 10 built Clang, LLD
  and the LLVM 21.1.8 tools with SDK 14.4. Clang, llvm-ar and LLD
  produced a signed C program that ran on this Mac. We verified
  all 16 signed images and 1,731 Intel objects in 81 archives.
  Only `dsymutil` imported CoreFoundation. The tools otherwise linked
  to libSystem and needed no other path in the store at runtime.
  The [store audit](../scripts/inspect-darwin-stdenv.py) verified all
  40 ordinary builds and 60 fixed outputs through LLVM. This build
  predates the change to keep just the Mach-O linker.
* **Runtimes built by that Clang.** Nix built compiler-rt, libunwind
  and libc++ with libc++abi for both targets. On each architecture a
  client loaded a Mach-O bundle with `dlopen`. A worker caught a C++
  exception thrown from the bundle. Cleanup ran first in the bundle,
  then in the caller and finally in a thread-local destructor.
  `llvm-dwarfdump` verified the debug information for the client and
  bundle. `llvm-symbolizer` found the source line for the entry point.
* **Intel from hex0 through Nixpkgs stage 1.** At `3c74ea8` Nix built
  both bootstrap files from the seed and ran the stage 1 client on
  this Mac under Rosetta. The store audit verified 67 local builds
  and 72 fixed outputs through the two files. We used that same
  stdenv to run the [Objective-C++ test](../nix/darwin-stdenv/check.nix)
  added later. The bundle retained 21 store paths. Checking their
  contents and the stage 1 client covered 41 signed images, seven
  scripts and 1,924 objects in 84 archives.
* **First native Arm builder.** The Intel Clang above cross-compiled
  Bash. Nix started that shell on Apple silicon to build compiler-rt,
  the C++ runtimes, the signer and the final Bash. The compiler-rt
  archives matched the earlier Arm build byte for byte. The module
  test above passed with the new runtimes.
* **From a separately built Clang.** We used the seed GCC chain to
  build Clang and LLD 21.1.8 outside Nix. We supplied these tools,
  Python and CMake to Nix as local inputs to test the later steps.
  Clang built compiler-rt, libunwind, libc++abi and libc++ for Intel
  and Arm. On each, a worker thread threw an exception from a shared
  library and caught it in the caller. Re-exporting libunwind made a
  plain C++ link resolve `_Unwind_Resume` through the new libc++ on both
  targets. A separate test observed all four destructors in order,
  including the thread-local destructor at exit.
* **Compiler helpers.** On Intel, converting 3.5 to half precision and
  back gave 2.19 when the compiler and its library disagreed on the
  return register. The [same test](../nix/native/check-builtins.c)
  now passes on both targets with either library search order. An
  Arm call to an out-of-line atomic helper also linked and ran.
* **Arm compiler.** The pilot Intel Clang built a native Arm compiler
  and tools inside Nix. We relinked LLD, llvm-objcopy and llvm-lipo
  against the resulting Arm libraries to test the later Darwin fixes.
* **Stage 1 on both processors.** The [Nixpkgs compiler wrapper](../nix/darwin-stdenv/check.nix)
  read a response file, compiled C, archived it and linked a profiled
  C++ program against CoreFoundation. Both programs printed 42. LLVM
  reported one call to `main`. Each program's only store dependency was
  its new runtime package. Each pilot supplied 39 signed images, seven
  scripts and 83 archives. We checked 1,922 objects on Intel and 2,033
  on Arm. A separate Objective-C++ test loaded a category from an
  archive, ran a block and caught an exception from a shared library.
  Both loader traces showed the new libc++ and libunwind alongside
  the system libraries loaded by Foundation.
  The [updated client](../nix/darwin-stdenv/check.nix) loads an
  `NSNumber` category from the same archive as the C function.
  On both pilots, omitting `-ObjC` lost the method and the program
  reported the missing category. With the flag, both printed 42
  and recorded one call to `main`.
* **Darwin tools.** The new `codesign_allocate` matched the output of
  cctools 1010.6 at two signature sizes on each target. For Intel,
  we built all eight Csu objects twice with the same Clang. The
  [assembly rules](../nix/darwin-stdenv/csu.patch) and the original
  `ld -r` rules gave identical linked instructions and matching
  external symbols with both LLD and ld64, with and without dead
  stripping. Both versions of [llvm-lipo](../nix/native/lipo-archives.patch)
  combined and separated Intel and Arm compiler-rt archives without
  changing either archive. We repeated the comparison with cctools.
* **Runtime dependencies.** We repeated both pilot handoffs with
  the Mach-O-only LLD. Each bundle retained 21 store paths and each
  unpacker retained 17, counting the output itself. A file tool with
  an extra link to the SDK caused Nix to reject both outputs.
  Checking every path in each bundle and the stage 1 client covered
  41 signed images and 83 archives per target, with 1,923 objects
  on Intel and 2,034 on Arm. This includes the original Clang, the
  copy beside its resource directory and the library loaded by `stdbuf`.
  We confirmed that both versions of `stdbuf` loaded that library.
  The only temporary build paths in the earlier pilots came from
  `jq --build-configuration`. Recording just the feature switches
  removed them. Nix reproduced both jq binaries with one build job
  after building them with two.
* **Intel packages.** An earlier stage 1 environment supplied with the
  new LLD and GNU tools built GMP, Coreutils, GNU libiconv and GNU
  Hello. GMP passed 199 tests and skipped `t-addaddmul`. Hello 2.12.3
  passed five tests and both install checks. Two tests skipped because
  macOS lacks `/dev/full` and the long-greeting test runs near a full
  moon. Separate checks exercised a broken pipe and a 20,480-byte
  greeting. The signed program linked only libiconv and libSystem.
  The updated Intel pilot repeated the Hello checks.
* **Arm packages.** The native Arm pilot built the same versions of
  GMP and Hello and saw the same test results, including the skips.
  The signed arm64 executable linked only libiconv and libSystem.
  It also passed the long greeting and broken pipe checks. On each
  processor both Perl interpreters loaded all 50 signed extensions
  and ran `List::Util::sum` on a second thread.
* **Source checks.** Both package graphs exclude the stock downloads.
  We verified the hashes of 200 distinct downloads for the later
  stages. The audit also checked 261 direct file inputs on Intel and
  248 on Arm. Nix verified the prepared sources, including LLVM 21
  on Intel and LLVM 23 on Arm, against the hashes in Nixpkgs.
* **Downstream plans.** On both systems, GNU Hello from
  [the final package set](../nix/darwin-stdenv/README.md#using-the-final-package-set)
  and a separate recipe using `callPackage` selected the same final
  stdenv as the audit. These were evaluations with building disabled.
* **Still to verify.** Build both handoffs from hex0 in Nix with the
  smaller linker. Rebuild Clang in the later Nixpkgs stages and
  check the final Darwin stdenv closure. The default flake still
  uses Nixpkgs' bootstrap files.

## 29 December 2026

The last complete signed shell run was at `721d791`. All 57 steps
passed from a [committed source archive](../scripts/package-source.py)
on an Apple M1 Pro running the Intel programs under Rosetta. GCC 10.5.0
built a 120-member core `libgcc.a`. The [goal test](../scripts/gcc10-goal-test.sh)
ran recursion and signed and unsigned 128-bit division. Both programs
returned 7. The link map showed `_divdi3.o` and `_udivdi3.o` from the
bootstrap archive.

The run took 55m 09s. See the [verification record](verification/shell-2026-12-29.json)
and [timings](PERFORMANCE.md). A later run at `620ef3c` was stopped
during step 55. Changes since the last pass include memory allocation,
temporary files and executable padding. They still need a complete run.

### Nix checkpoints

These checks ran separately while the recipes were changing.

* **Intel before stdenv.** The independent graph reached GCC 4.6.4
  with C and C++. The Coreutils and noninteractive Bash builds also
  passed. The next day's run covered `file-tools` too.
* **Native Apple silicon.** M2-Planet rebuilt itself twice with identical
  output. Starting from the Intel and arm64 seeds produced the same
  arm64 `expand-response-params` executable. Its SHA-256 was
  `cdc332b1788d699f22bdd8a54637c3ceb7285682d40ea152424a40d5400c38a8`.
* **Nixpkgs.** Both [compiler wrapper tests](../nix/darwin-stage0.nix)
  passed with the seed-built response-file helper. Nixpkgs supplied
  Clang, the SDK and the Darwin bootstrap tools. Replacing the full
  binary bundle remains open.
* **Later GCC releases.** Individual builds reached GCC 10 and GCC 16.2.0.
  The strict GCC 16 rebuild and [GNU Hello comparison](../nix/gnu-hello.nix)
  remain unverified together. The retained bootstrap hash comes from the
  older GCC 15 comparison. The Nixpkgs reference is checked separately.

## Earlier runs

Entries below describe the versions, step numbers and paths at the time.
The shell recipes moved from `bake/` to the repository root in July.
Use [the manifest](../steps/manifest) for today's build order.

## Fresh `e2e-rework` full shell verification (2026-11-24)

All **64 steps passed** from a clean source export of
`7720f06d61d3f212f20b8dbe2d93e77c72bdf44f` on stock macOS with Rosetta,
signing enabled, and stub libgcc forbidden. GCC 10 recursion and signed/unsigned
128-bit division returned 7 and the link maps identified the bootstrap core
`libgcc.a`. Strict `cc1` and `xgcc` signatures, the seed-built formatter
fixture, and committed source integrity also passed. Build wall time was
29,507.15 seconds (8h11m47s), not a benchmark. See the
[verification record](verification/e2e-rework-shell-2026-11-24.json).
The strict Nix compiler/Hello gates are not covered by this result.

## Earlier reconstructed proposal full shell verification (2026-11-19)

A fresh source archive at `132ae81b92565dfefc2a328eb8fcd952589dcd7d` passed
all **64 shell steps**, followed by GCC 10 recursion and signed/unsigned
128-bit division tests. Link maps confirmed the division helpers came from
the from-seed 134-member core `libgcc.a`. Strict signatures passed for `cc1`
and `xgcc`; committed contents, modes and source symlinks were unchanged.

This signed correctness run took 33,811.79 seconds (9h23m32s), with no
claim of controlled benchmark conditions. The remaining Nix compiler/Hello
checks and host-tool trust boundaries are separate from this result. See
[PROPOSAL-FINAL.md](PROPOSAL-FINAL.md) and its
[full shell verification record](verification/proposal-final-shell-2026-11-19.json).
Logs and outputs: `/private/tmp/darwin-proposal-full-3_h8zbbz/`.

Subsequent Nix installed-output checks exposed a padding defect in the **shared**
bootstrap formatter. The radix-length fix passed before/after tests compiled by
the existing from-seed TinyCC, and new runtime/digest gates were added. Because
this changes a shell input too, the November 19 success did not cover it.
See `PROPOSAL-FINAL.md` for the focused verification.

The first fresh rerun (`df66334`) passed 63/64 steps, then exposed incorrect
`%#08x` prefix/padding order in GCC 10's generated `insn-opinit.c`. The subsequent
prefix fix passed 640 seed-compiled formatter/reference comparisons and a replay
of the actual generator whose output compiled with the seed-built GCC 4.6 C++
compiler. The November 24 shell rerun verified the fix end to end. The strict
Nix end-to-end rerun remains pending; the failed run and original objects were
retained without alteration.

## Shell bootstrap refresh verification (2026-10-05)

A scratch build at `TARGET=/tmp/darwin-refresh-baseline` ran from the seed
through GCC 4.6, its C++ frontend/libstdc++, and GCC 10 `cc1`/`xgcc`. The
initial step-55 run stopped at the core-runtime check: `_divdi3` emitted
malformed exception-table assembly referencing `__gcc_personality_v0`, and
only 84 archive members had built. The minimum-member check correctly failed.

`scripts/gcc10-build-libgcc.sh` now builds the explicit `libgcc.a` target,
excluding the unsupported EH sources and disabling exception handling for
division helpers. Configure/build failures are fatal: it no longer archives
whatever `.o` files happened to exist after a failed `all-target-libgcc`.
The underlying exception-table code-generation bug is **not** fixed; this
runtime intentionally remains core-only, without exception support.

Verification after the fix:

- Kept the from-seed compiler outputs and resumed the failed runtime phase;
  did not repeat the multi-hour compiler builds.
- Moved the entire target-libgcc build directory aside, then configured and
  rebuilt it from scratch with the updated helper: **134 core members**.
  The archive now contains the declared core prerequisites, not a glob that
  can accidentally include unrelated objects from a partial build.
- `scripts/gcc10-goal-test.sh` exited zero: recursive Fibonacci and explicit
  signed/unsigned 128-bit division each returned **7**. Link-map checks prove
  `_divdi3.o` and `_udivdi3.o` were loaded from the bootstrap `libgcc.a`.
- A shadow compiler directory with a symbol-less `libgcc.a` was rejected by
  the goal test. This matters because libSystem exports division helpers too:
  a successful compile/link/run alone does not prove the core archive works.
- All **15** maintainer regression tests passed (metrics, wrapper staging,
  resume environment, runtime failure handling and link-map enforcement).

The host assembler/linker/archive tools and the `libgcc_eh`/`libgcc_s`/
`libemutls_w` stubs remain the documented platform boundaries. No core-libgcc
stub fallback was enabled. This verification covers the shell track, not the
Nix GCC-latest/Hello gate.

## ✅✅ FULL FROM-SEED REPRODUCIBILITY VERIFIED (2026-06-03)

`sh bake/build.sh` rebuilds the **entire** chain from the committed 4 KB hex0
seed to a working gcc-10 `cc1` + `xgcc` — verified end-to-end into a scratch
tree (`TARGET=/tmp/bake-verify`), `scripts/gcc10-goal-test.sh` returns **7**
(xgcc compiles & runs C; cc1 is the full 44 MB binary, runs clean).

> **De-awk verification + the cc1-link root cause (2026-06-03).** After porting
> all six link tools to chain-built C (steps 44b–44g, see REVIEW.md), the cc1 was
> re-linked with the de-awk'd wrapper as an end-to-end proof. That re-link — of
> the single largest object in the whole build (a ~335 MB combined M1) — kept
> dying mid-link with no diagnostic. **Root cause: the M2libc bump allocator.**
> The chain link tools (`m1-to-hex2`, `hex2`) are M2libc programs whose heap is a
> single *fixed*, non-growing `mmap` pool — 1.79 GB via the Darwin `brk` shim
> (`M2libc/amd64/Darwin/unistd.c`) and 512 MB in `bootstrap.c`. m1-to-hex2 loading
> the 335 MB combined M1 plus its label/output tables overran the pool; `malloc`
> returned NULL and the tool crashed silently. It was a fixed-pool *code* bug, not
> an OS-memory limit (the host has 34 GB RAM and unlimited address space).
> **Fix (commit ab4ebf1):** both pools enlarged to 4 GB (computed at runtime —
> M2-Planet truncates integer literals > 2³¹). With the 4 GB-pool tools the cc1
> re-link completes: the full 44 MB Mach-O cc1 links clean (`otool` reports no
> "past end of file"), and the de-awk'd from-seed `xgcc` passes the goal test (7).

Repro bugs found & fixed while making the manual build reproduce from scratch:

- **mes brk pool** computed at runtime to 4 GB (M2-Planet truncates the literal) — `mes-darwin/lib/darwin/brk.c`.
- **synth-label injector** auto-vivify guard + `tr`-flatten of the giant cc1 M1 line — `scripts/tinycc/{synth-inject.awk,tcc-darwin-cc-bash3.sh}`.
- **gcc-10 source patches** matched to pristine 10.4.0 (`__FUNCTION__`, PCH) — `steps/53b`.
- **`make -f -` hang** fixed by running each step with stdin `</dev/null` — `build.sh`.
- **gcc-4.6 libstdc++** built + **published to top-level `libstdc++.a`** (the g++ wrapper silently skips a missing top-level `.a`, which dropped every libstdc++ symbol and made hex2 abort at `std::_Rb_tree_increment`, truncating cc1) — `steps/52b`.
- **`AR=ar` in build-libcpp** resolved to `boot-ar` via PATH so genmatch links — `steps/55`.
- **libgcc/emutls stubs** built as x86_64 Mach-O (system ld rejects boot-ar ELF) — `steps/55`.
- **M2libc heap cap** — the chain link tools' fixed bump-allocator pool (1.79 GB `brk` + 512 MB `bootstrap.c`) overflowed on the 335 MB combined M1 → silent `malloc` NULL → cc1 link crash; enlarged both to 4 GB (commit ab4ebf1) — `M2libc/amd64/Darwin/{unistd,bootstrap}.c`.

Step ordering matters: 52b (libstdc++) precedes 54 (gcc-10 configure) so the
`clock_t` conftest sees `<new>`. The archive-resolve symbol cache flakes empty
member TSVs when the disk/`/tmp` is near-full during prep (writes truncate);
keep headroom (a clean `sh build.sh` re-preps fine with space).

## Clean-clean from-seed audit (2026-06-04/05, `TARGET=/tmp/bake-verify2`)

> **✅ CONFIRMED (2026-06-05): a fully COLD archive cache reproduces a working
> gcc-10 cc1 + xgcc.** After the four fixes below, a `BOOT_START_FROM=55` run with
> the archive resolve-cache **deleted** rebuilt cc1 (insn-emit.o/member-160 now
> correctly selected and built, 11.9 MB M1), installed the real 146-member core
> libgcc.a, and `scripts/gcc10-goal-test.sh` returned **7**. The cold-cache cc1
> link — the scenario that exposed all four bugs — now reproduces end-to-end.

A second from-seed run into a **pristine** tree (separate from the warm
`/tmp/bake-verify`) confirmed the chain reproduces seed → gcc-4.6 → gcc-10
`all-gcc` *compile*, and caught four genuine reproducibility bugs, all now fixed:

- **boot-ar symlink (commit ac097b8)** — step 55 symlinked `ar` to the
  `scripts/boot-ar` *shim*, whose `TARGET` fallback (`$dir/../target`) is wrong
  for a scratch `TARGET`, so gcc-10's build-side libcpp sub-make (no `TARGET` in
  its env) produced an EMPTY `libcpp.a` and genmatch failed to link. Now points
  at the self-contained `$TARGET/bin/boot-ar` binary.

Two further end-stage blockers surfaced that the warm tree had only gotten past
via hand-placed artifacts — both are real gaps in the committed step 55:

- **gcov-tool / `nftw` (fixed, step 55)** — `make all-gcc` also links the
  coverage programs gcov / gcov-dump / gcov-tool, which are NOT bootstrap-goal
  binaries. gcov-tool references libc `nftw(3)`, absent from the chain sysroot,
  so a from-seed link dies `Target label nftw is not valid` and `-j1` make stops
  *before* cc1. The warm tree only passed because a 1 MB gcov-tool stub had been
  hand-placed (mtime 2027 ⇒ make skipped it). Step 55 now pre-places executable
  stubs (far-future mtime) for all three so make skips the link. These tools are
  never run on the cc1/xgcc goal path.
- **cc1-link `gen_blockage` — pipefail/SIGPIPE in the archive resolver (FIXED,
  `scripts/tinycc/tcc-darwin-cc-bash3.sh`)** — on a cold-cache cc1 link, hex2
  aborted `Target label _Z12gen_blockagev is not valid`. Root cause: the wrapper
  runs `set -eo pipefail`, and `archive_member_needed()` decided "is this member
  needed?" with `comm -12 D unresolved | grep -q .`. For a member with a **large**
  defined∩unresolved intersection (insn-emit.o = 6508 common symbols, >64 KB pipe
  buffer), `grep -q` exits on the first match and closes the pipe, `comm` then dies
  with **SIGPIPE** (exit 141), and **pipefail propagates that failure** — so the
  member is wrongly judged *not needed*, never selected, its M1 never built, and
  its gen_blockage definition silently dropped from the link. Small members
  (intersection fits the pipe buffer, comm finishes before grep exits) were
  unaffected — which is why only big definers failed, and why the bug was
  load/scheduling-sensitive (an isolated subshell didn't reproduce; a tight
  `set -eo pipefail` loop reproduced it 30/30). Fix: write the intersection to a
  file and test `[ -s "$d.i" ]` instead of piping into `grep -q` — no early reader,
  no SIGPIPE (verified 30/30 correct). This is a genuine resolver-correctness bug
  the warm tree had only dodged because member-160.M1 was already cached.

Faithfulness (2026-06-03): the gcc-10/gcc-4.6 LINK PATH is now host-awk-free.
Every host tool that did translation/symbol-resolution/layout in tcc-darwin-cc is
a chain-built C tool compiled by tcc-darwin-cc itself (steps 44b–44g): boot-ar
(archiver), m1-split (code/data split), tsv-col (symbol-set), ctor-table (C++
ctor table), line-rewrite (Mach-O load-command template), synth-inject
(cross-object label injector); the layout `sed` and `cksum|awk` are gone too, and
gcc-4.6 libgcc selection routes through tsv-col. See bake/REVIEW.md for the
audit + round-2 verdict. Acknowledged remaining impurities (documented, not in
the gcc-link translation path): pre-tcc Mes/stage0 M1-split awk in the early
steps (21/25/26/27/31/33/35/36/38/40/42 — before the C compiler exists); the
system `as`/`ld` used by the from-seed `xgcc` for all target codegen (the chain
has no native Mach-O assembler/exe-linker); the EH/unwind `libgcc_eh` stub (needs
`<pthread.h>` + the cc1 TLS-asm fix); SHA256-pinned upstream tarballs.  (The
`build.sh` stdin-`</dev/null` is **not** an impurity — running a build step with
stdin closed is standard hygiene; it only makes a `make -f -` configure probe
fail fast.  A chain-libc `mkstemp` would let `make -f -` work but is optional
completeness, not a faithfulness issue.)

### Real core libgcc.a (2026-06-04)

The step-55 empty stub `libgcc.a` is replaced by a **real** archive (146 Mach-O
members — `__divdi3`, `__udivdi3`, `__divtf3`, `__multf3`, the soft-float and
`__int`/`__float` conversion routines, etc.) compiled by the from-seed `xgcc`
itself (`scripts/gcc10-build-libgcc.sh`).  Verified: the goal test still returns
7, and a `__float128` program (needs `__divtf3`/`__multf3`) links against the
real libgcc but **fails to link** against the symbol-less stub.  Building it
surfaced three from-seed-compiler bugs, each worked around (not yet root-fixed):

- **xgcc driver segfaults reading any external `specs` file** (a `read_specs`
  bug) — even an empty one or its own byte-identical `-dumpspecs`.  The built-in
  specs are used when no file is present, so the `specs` make target is
  neutralised to emit no file.  (The goal test passed all along only because no
  `specs` file was present.)
- **cc1 segfaults at -O1/-O2** compiling the overflow-checked arithmetic routines
  (e.g. `_mulvdi3`) — libgcc is built at -O0.
- **cc1 emits corrupted TLS assembly** that the system `as` rejects — this blocks
  `_eprintf` (a non-essential assert helper touching the `stderr` TLS), which is
  excluded.  Localized (2026-06-04): for `__thread` access cc1 emits a *binary*
  `.s` with `movq ___emutls_v.x(%rip)\x00@gottpof, %rax` — a NUL byte injected and
  `@gottpoff` truncated by one char.  Two layers: (a) it wrongly takes the native
  ELF `@gottpoff` path for an *emutls* variable (Darwin should reference the var
  plainly), and (b) the string is corrupted — a runtime miscompile in cc1's i386
  operand printer (`gcc/config/i386/i386.c` ~11806-11825), not a source bug.

The EH/unwind `libgcc_eh` is the one remaining stub (its `unwind-dw2.c` needs
`<pthread.h>`); C programs (the goal) need only the core `-lgcc`.

## ✅ gcc-10 cc1 + xgcc from the seed (2026-06-02)

gcc-10.4.0's `cc1` and `xgcc`, built entirely from the 4 KB hex0 seed through
the bake chain (gcc-4.6 g++ → tcc-darwin-cc → elf64-to-m1 → m1-to-hex2 → hex2),
**compile and run real C correctly**:

```
B=bake/target/work/gcc10-all-gcc/build
SDKROOT=$(xcrun --show-sdk-path) $B/gcc/xgcc -B$B/gcc/ hello.c -o hello && ./hello   # => 7
```

Also verified: a freestanding program with recursion (`fib`), loops and arrays
returns 7 at both `-O0` and `-O1`.

**The long-standing "gcc-10 miscompile wall" was NEVER a compiler miscompile** —
it was four bugs in the bake toolchain's link/runtime path, each found, fixed,
validated and committed:

1. `64e9bfc` **scripts/tinycc/synth-inject.awk** — precise cross-object
   `<sym>_plus_<hex>` synth-label injector (the cap-0x40 blanket missed far
   offsets like C++ vtable slots) → cc1 *links* (44 MB Mach-O).
2. `b016ef9` **crt1 + tcc-darwin-cc** — run C++ global constructors at startup.
   gcc registers each TU's `_GLOBAL__sub_I_*` via a Mach-O `.mod_init_func`
   pointer the as-filter/tcc/elf64-to-m1 chain dropped, so global C++ objects
   kept NULL vtables. tcc-darwin-cc now builds an init-array; crt1 calls it.
3. `04a19e0` **crt1** — pass argc/argv to main. The Mach-O entry is LC_MAIN-style
   (rdi=argc, rsi=argv, rdx=envp); the ctor loop above clobbered the caller-saved
   arg registers, so cc1's `main(argc,argv)` got garbage. Saved/restored them.
4. `6be4d86` **tools/elf64-to-m1.M1** — the abs64/abs32 *data*-reloc synth-label
   suffix must be the RELATIVE addend, not `sym.value + addend` (absolute). The
   code-reloc path was already relative; the DRELOC paths were not. gcc-10's
   `builtin_structptr_types[].base = global_trees+0x1e8` therefore resolved to
   `global_trees+0x14b0` (= global_trees value 0x12c8 in tree.o + 0x1e8) and fed
   a garbage type into `build_variant_type_copy` → crash deep in compilation init.

### gcc-10 source patches (codified in `bake/steps/53b-gcc10-patches.sh`)

Bootstrap-environment workarounds (not gcc-correctness fixes), applied after the
gcc-10 source is staged:
- `gcc/system.h` + `gcc/ipa-icf-gimple.h` — force `__FUNCTION__`/`__func__` to the
  literal `"?"`/`""` (our from-seed cc1plus miscompiles the synthetic
  `make_fname_decl` VAR_DECL; these are diagnostic strings only, no codegen).
- `gcc/config/host-darwin.c` — 1 GB PCH buffer → 1 MB (hex2 materialises .bss as
  explicit zero bytes), and the page-align `gcc_assert` in
  `darwin_gt_pch_use_address` → graceful PCH-disable (hex2 ignores
  `aligned(16384)`; PCH is never used in the bootstrap).

NB: `53b` was written from the known edits; verify it against a fresh `53` unpack
once `xz` is on PATH (the codification host lacked it).

### Open follow-ups (none block the milestone)
- `-O2` ICE in some optimization pass (cc1 compiles fine at -O0/-O1).
- Modern macOS SDK headers use `__has_attribute(unsafe_buffer_usage)` which
  gcc-10's preprocessor rejects (`stdio.h` fails) — header incompat, not a
  compiler bug. Freestanding C works.
- The link currently needs empty stub `lib{gcc,gcc_eh,gcc_s,emutls_w}.a` in
  `$B/gcc/` + `SDKROOT` for `-lSystem`; building real libgcc/emutls with the
  now-working xgcc (`make all-target-libgcc`) would remove the stubs.
- The `DRELOC_default` path in `tools/elf64-to-m1.M1` (~line 2040) still uses the
  absolute addend; harmless today (not hit) but should match abs64/abs32.

## ✅ Full gcc-4.6 bootstrap (2026-05-28)

`bake/target/gcc46-bootstrap/bin/gcc` is a working GCC 4.6.4 driver
(xgcc + cc1 + libgcc + a tcc-compiled C `bootstrap-as`) that compiles
and runs C programs — all from the 4 KB seed, no Nix, no bootstrap-tools,
and **no host awk** in the assembly path.  Steps 48→49→50 all green.

Bugs fixed to get here (each surfaced the next):
1. tcc libc self-recursive int↔float helpers (make stack overflow) — e2161fc
2. Apple ar can't archive ELF (empty libs) → boot-ar — 65431d7
3. UTF-8 collation broke gcc's option dedup → LC_ALL=C — 5066486
4. root tcc-darwin-cc not executable (libgcc `as`) — 0c0c876
5. tcc assembler chokes on DWARF .file/.loc and GAS .p2align — 57240ca/.p2align
6. **host-awk asm filter → tcc-compiled C translator** (byte-identical
   over the 77-file/116k-line libgcc corpus) — b398738
7. bash-3.2 empty-array under set -u in the gcc driver — 17506b7

## ✅ gcc-4.6 all-gcc builds (2026-05-28)

`bake/target/gcc46-all-gcc/bin/xgcc` is a working **GCC 4.6.4** C
front-end (xgcc + cc1, 51 MB), built from the 4 KB seed with no Nix and
no bootstrap-tools.  Three bugs had to be fixed to get here, each
surfacing the next as the build progressed:

1. **tcc libc self-recursion** — `__floatundidf` & 3 other unsigned
   64-bit int↔float helpers were plain casts that tcc lowers back into
   calls to themselves → make stack-overflowed in libiberty.  Fixed in
   `bootstrap/tinycc-sysv-libc.c` (commit e2161fc).
2. **Apple ar can't archive ELF** — `/usr/bin/ar` silently drops our
   ELF objects, leaving libgmp/libmpfr/libmpc empty (mpc configure then
   fails its MPFR ABI link).  Added `bake/scripts/boot-ar.py` (BSD-format
   ELF archiver) + no-op `boot-ranlib` (commit 65431d7).
3. **UTF-8 collation broke gcc's option dedup** — opt-gather.awk sorts
   .opt records and opth-gen.awk merges *adjacent* identical option
   names; UTF-8 collation separated the two `-C` records → duplicate
   `OPT_C` in options.h.  Forced `LC_ALL=C` (commit 5066486).

## Historical 2026-05 Snapshot

The following sections are retained as a chronological snapshot from before
the gcc-4.6/gcc-10 shell-track resolution.  They are superseded by the green
current status at the top of this file.

### Working binaries (target/bin/)

22 working binaries: hex0, hex1-darwin, hex2-darwin, catm-darwin,
M0-darwin, macho-patcher, cc_arch-darwin, M2-darwin, blood-macho-0,
M1-0, hex2-1, M1, hex2, kaem, M2-Planet, mes-m2, elf64-to-m1,
hex2-data-relocs, m1-to-hex2, tcc, tcc-self, tcc-boot1, tcc-boot2,
tcc-boot3, tcc-darwin-cc, make.

All built from `seed/hex0-amd64-darwin` (4096 bytes) + auditable
text source + Apple's `/bin/sh` and `/usr/bin/{ar,nm,ranlib,...}`.
NO nixpkgs, NO bootstrap-tools.tar.xz.

### Verified

- `tcc-darwin-cc hello.c -o hello && ./hello` → exit 42 ✓
- `make --version` → GNU Make 4.4.1 ✓
- All tinycc bootstrap stages converge: tcc-boot1.o == tcc-boot2.o
  byte-identical ✓
- The 6 pure stage0 phases (hex0/hex1/hex2/catm/M0/macho-patcher)
  produce binaries byte-identical to the Nix-built equivalents ✓

### Blocked

**`make` segfaults on `include` directive with multi-prerequisite
target files.**  Repro:

```sh
mkdir sub
: > sub/conftest.c
for i in 1 2 3 4 5 6; do echo '#include' >> sub/conftest.c; touch sub/conftst$i.h; done
echo "include sub/conftest.Po" > confmf
echo "sub/conftest.o: sub/conftest.c sub/conftst1.h sub/conftst2.h sub/conftst3.h sub/conftst4.h sub/conftst5.h sub/conftst6.h" > sub/conftest.Po
target/bin/make -s -f confmf  ## exits 139 (SIGSEGV)
```

This blocks gcc-4.6's all-gcc build (zlib/configure invokes this
exact pattern when probing for depcomp mode).

Likely a tcc codegen issue in some make code path.  Workaround
options:
* Replace tcc with an inherently more conservative codegen (later
  tinycc has options for this).
* Patch GNU Make's source to avoid the bad path.
* Get gcc-4.6 working with a different make (e.g. Homebrew's gmake)
  long enough to bootstrap a non-tcc gcc, then rebuild make with gcc.

## Trust anchor inventory

* `seed/hex0-amd64-darwin` (4096 bytes Mach-O)
* `sources/*.hex0`, `*.hex2` — auditable text
* `sources/stage0-posix/` — vendored snapshot of oriansj/stage0-posix-1.9.1
* `sources/tinycc/` — vendored tinycc-bootstrappable + mes-bootstrap patch
* `sources/mes-darwin/` — Darwin-specific mes overlay
* Tarballs (downloaded with SHA256 verification by scripts/fetch-sources.sh):
  - mes-0.27.1.tar.gz
  - nyacc-1.09.1.tar.gz
  - make-4.4.1.tar.gz
  - gcc-4.6.4.tar.bz2
  - gmp-4.3.2.tar.bz2, mpfr-2.4.2.tar.bz2, mpc-0.8.1.tar.gz
* Apple-signed system components: `/bin/sh`, `/bin/bash`, `/usr/bin/{ar,nm,ranlib,strip,lipo,otool,perl,sed,grep,...}`
* Darwin kernel + `/usr/lib/dyld`

## Historical step inventory

Historical inventory from before the gcc-4.6 + gcc-10 resolution:
50 numbered step scripts in `bake/steps/`:

* 01-14: stage0 chain (hex0 through kaem)
* 15-20: mes/mescc/nyacc
* 21-26: mescc-libc layers
* 27-44: tinycc bootstrap (mescc-link through darwin-cc)
* 45: GNU Make 4.4.1
* 46-47: gcc-4.6 source + Darwin patches
* 48-50: gcc-4.6 all-gcc, libgcc, bootstrap (skeletons; blocked on make)

## tcc-make crash root cause (narrowed)

Minimal repro:

```sh
PATH=bake/target/bin:/usr/bin:/bin
echo 'foo: foo.c'      > mf  # any prereq containing a dot crashes
echo '	@echo ok'     >> mf
touch foo.c
make -f mf  # exits 139 (SIGSEGV)
```

The crash is in make's prereq-handling code path when a prereq filename
contains a dot — this is the path that interfaces with implicit rules.
The bug is present even with `-r` (no built-in rules), so it's not in
pattern-rule lookup itself but in lower-level filename processing.

By contrast, `foo.o: bar` (dot only in target) DOES work.  And dot-free
targets/prereqs work fine.

This is consistent with a tcc codegen bug in some pointer-arithmetic
path that handles the dot character in filenames.  GCC bootstrap is
blocked here.

## Crash pinpointed: pattern_search() implicit-rule machinery

Confirmed via `make -d`: the SIGSEGV fires immediately after
`Considering target file 'foo'` → `File 'foo' does not exist` →
implicit-rule search on the dotted prerequisite.

Proof it's the implicit-rule path: giving the dotted prereq its own
explicit rule (even an empty `foo.c:` rule) makes the crash vanish.
The crash only happens when make falls through to `pattern_search()`
(src/implicit.c) for a name containing a dot.

`pattern_search` uses `alloca` in 4 places (lines 236, 496, 892, 1107),
including `alloca(sizeof(struct file))`.  We build make with
`-Dalloca=malloc` because **tcc-darwin-cc has no working alloca**
(`alloca(64)` → "Target label alloca is not valid" at link, since our
minimal libc exports no alloca symbol and tcc's builtin isn't wired
for the Darwin target).

Candidate root causes (unverified):
* A tcc codegen bug in `pattern_search`'s heavy pointer arithmetic /
  struct-array handling (`struct patdeps *deplist`, stem splitting).
* The `alloca→malloc` substitution interacting badly with code that
  assumes alloca's stack-scoped lifetime (e.g. a pointer kept past the
  malloc block being reused/clobbered).

Next debugging directions:
* Add printf tracing inside pattern_search (recompile just implicit.c)
  to find the faulting line.
* Provide a real heap-based alloca shim that tracks and frees per-call
  rather than leaking, in case lifetime is the issue.
* Try building make with a newer tinycc that has Darwin alloca support.
* Cross-check against live-bootstrap: their tcc-built make runs on
  Linux, so compare the Darwin-specific delta (our libc + wrapper).

## Codegen reproducer: basic patterns are fine

A standalone C program reproducing pattern_search's core shape —
dotted-name stem split via strrchr, a malloc-backed `alloca`, a
`struct dep[]` array built with pointer arithmetic and indexed back —
compiles and runs correctly under tcc-darwin-cc.

So the fault is NOT in those basic patterns.  It's a more specific
construct inside the real `pattern_search` (function-pointer calls,
a global rule table walk, recursion, or a particular struct layout).

Finding it requires recompiling src/implicit.c with printf tracing
bracketing each phase of pattern_search and re-linking make — an
interactive debug cycle, not a blind one.  Parking here: the
no-Nix bootstrap is complete and verified through tcc-darwin-cc +
GNU Make; gcc-4.6 is the one remaining blocker and it is localized
to a single function with a clear (if laborious) path to a fix.

## Recompile-to-trace is blocked by header sensitivity

Attempted the documented next step (recompile src/implicit.c with
printf tracing to find the faulting line).  Hit a wall: standalone
recompilation of implicit.c with the build's exact CFLAGS fails with
`makeint.h:310: incompatible redefinition of 'mode_t'`, even though
step 45's full build compiled the same file successfully.

Root cause of the recompile failure: makeint.h's mode_t typedef is
gated on a fragile combination of HAVE_UMASK / HAVE_UNISTD_H /
STDC_HEADERS plus whatever the tcc-darwin-bootstrap headers already
typedef mode_t as.  The combination that step-45's build used cannot
be trivially reproduced in a one-off `tcc-darwin-cc -c implicit.c`
invocation — the tcc-darwin-cc wrapper's input-combining + caching
makes per-file recompilation non-faithful to the in-build compile.

Implication: the make `pattern_search` crash debugging needs to be
driven *through* a controlled rebuild of all of make (so each .o is
compiled in the same wrapper context the build used), with tracing
baked into the source before step 45 runs — not via standalone
recompiles afterward.  That is an interactive cycle.

This iteration's net finding: the recompile path is itself
environment-sensitive; future debugging should instrument
src/implicit.c in bake/sources before invoking step 45, then run the
full GNU Make build, rather than recompiling one object post-hoc.

## ROOT CAUSE FOUND: tcc integrated-compile preprocessor ≠ tcc -E

Interactive debugging localized the real bug. It is NOT make-specific:

* `tcc-darwin-cc <full CFLAGS> -E src/implicit.c` produces **correct**
  preprocessed output — the `#if !defined(HAVE_UMASK)` block at
  makeint.h:309 is correctly DEAD (0 `typedef int mode_t`, 1
  `typedef unsigned short mode_t` from sys/stat.h).
* `tcc-darwin-cc <full CFLAGS> -c src/implicit.c` (integrated compile)
  ERRORS with `makeint.h:310: incompatible redefinition of 'mode_t'`
  — i.e. the integrated path evaluates the SAME `#if` as LIVE.

So tcc's integrated-compile preprocessor diverges from its standalone
`-E` preprocessor.  The divergence is triggered by macro-table state:
it appears only when `-DSTDC_HEADERS` is also present (which makes
makeint.h pull <stdlib.h>+<string.h>, adding many more macros), and
HAVE_UMASK is dropped/misread by the integrated path under that load.

This strongly implies the `pattern_search` SIGSEGV is the SAME class
of bug — the integrated compiler mis-evaluating a conditional or
mis-tracking macro state, here manifesting as miscompiled code rather
than a visible error.  It also explains the build's non-determinism:
the bug is sensitive to how many macros are live.

## Fix direction: two-phase compile (-E then compile the .i)

Since tcc's `-E` is correct, the fix is to make tcc-darwin-cc compile
in two phases: run `@TCC@ -E ... > x.i` then `@TCC@ -c x.i`.  The
fully-preprocessed `.i` has no `#if`/`#define` directives left, so the
buggy integrated conditional-evaluation never runs.

Validated so far: `-E` output for implicit.c is correct.  Compiling
that `.i` standalone hit only a *reduced-flags* artifact (intmax_t
undefined because the quick test dropped -DNO_ARCHIVES); with the full
flag set the `.i` is self-contained.

NEXT TASK (loop): add a two-phase `-E`→compile mode to
scripts/tinycc/tcc-darwin-cc-bash3.sh, rebuild GNU Make via step 45,
and re-test `make -f mf` on a dotted-prereq Makefile.  If the crash is
gone, run step 48 (gcc-4.6 all-gcc) to completion.

## Refined: macro hash-COLLISION bug in our tcc (not -E vs -c, not count)

Further bisection corrected the earlier hypotheses:

* It is NOT -E vs -c: `-E` and `-c` agree; both lose the macro.
* It is NOT macro count: 21 synthetic `-DHAVE_THING1..20 -DHAVE_UMASK`
  all survive.  Real names are the trigger.
* It IS specific macro-name collisions: the real first-17 HAVE_*
  macros + HAVE_UMASK make `defined(HAVE_UMASK)` return false, while
  neither the first 8 nor macros 9-17 alone do.  Cumulative, name-
  dependent → a hash-bucket collision our tcc mis-handles.

Conclusion: our `tcc-boot3` has a miscompiled macro table / collision
chain in tccpp.c (upstream tinycc handles thousands of macros fine).
`defined()` and macro expansion silently lose entries when enough
real-world names land in colliding buckets.  This is the true root
cause of BOTH the gcc-4.6 mode_t error AND, almost certainly, the
make `pattern_search` SIGSEGV (a different lost macro changing codegen).

### Why workarounds don't fully fix it
* Two-phase `-E`→compile: useless, `-E` is equally affected.
* File `#define`s instead of `-D`: only helps if names don't collide;
  the real names still collide.
* Per-symptom patches (e.g. force mode_t agreement) would unblock the
  mode_t error but not other lost-macro miscompiles like pattern_search.

### Real fix (loop task)
Repair the macro hash/collision handling in our tcc.  Path:
1. Rebuild tcc-boot3 with tccpp.c instrumented (count collisions,
   verify `find_macro`/`define_find` chain walking) to confirm the
   chain-walk is the miscompiled spot.
2. Identify which earlier compiler stage (mescc vs an earlier tcc)
   miscompiles that specific construct in tccpp.c, and either fix the
   construct (rewrite the chain walk in a tcc-codegen-safe way) or fix
   the upstream stage.
3. Rebuild the tcc chain, re-verify `defined(HAVE_UMASK)` survives the
   full gcc-4.6 flag set, then run step 45 (make) + step 48 (all-gcc).

## Update: recompile failure may be a mutated-tree artifact

Important caveat discovered while debugging: step 45 DID successfully
compile implicit.o (all 30 make objects share build timestamp
23:19:37, and the script's `set -eu` would have aborted on any
failed compile).  Yet recompiling implicit.c *now*, in the same
working tree, fails deterministically (5/5) on the mode_t error.

Between the successful build and now, the working tree was mutated by
debugging experiments (fprintf edits + restores, partial step re-runs,
patch_replace tests).  The current `src/config.h` / headers may differ
from what step 45's clean run produced.

So the open question is sharper: is the macro-loss bug
(a) real and reproducible from a clean build, or
(b) an artifact of the mutated tree (e.g. a corrupted config.h)?

Decisive experiment now running: a FRESH `bake/steps/45-gnumake.sh`
(re-extracts make-4.4.1.tar.gz, regenerates config.h, recompiles all
30 objects).  Outcomes:
* If the fresh build's implicit.c compile FAILS → bug is real; proceed
  to traced-tcc rebuild.
* If it SUCCEEDS and `make` still SIGSEGVs on dotted prereqs → the
  pattern_search miscompile is real and separate from the recompile
  artifact; instrument that.
* If it SUCCEEDS and `make` no longer crashes → the earlier crash was
  itself a mutated-tree artifact and gcc-4.6 may just work.

Earlier ruled-out (still valid): not -E-vs-c divergence, not macro
count (2000 synthetic idents fine), not tok_alloc hash collision
(HAVE_UMASK alone in bucket 1274), not table_ident 512-realloc.

## BREAKTHROUGH: the make crash was a mutated-tree artifact

Fresh `bake/steps/45-gnumake.sh` (re-extract + regenerate config.h +
recompile all 30 objects) → builds clean, AND the resulting make:
* `foo: foo.c` dotted-prereq Makefile → exit 0 (NO crash)
* zlib-style `include sub/conftest.Po` pattern → exit 0 (NO crash)

So the earlier `pattern_search` SIGSEGV was NOT a tcc codegen/macro
bug.  It came from a make binary built in a tree that my own
debugging experiments had corrupted (stray fprintf edits, partial
step re-runs, patch_replace tests left src/ + config.h inconsistent).
A clean rebuild produces a fully working make.

Lesson: do destructive debugging in a COPY, never in target/work/.

Next: re-run gcc-4.6 all-gcc (step 48) with the clean make.  The
original all-gcc failure was zlib/configure's make invocations
segfaulting — which was the same corrupted-make symptom.  With a
clean make this should now proceed.

## REAL bug found via macOS crash report: make stack overflow (self-recursion)

The gcc-4.6 all-gcc build deterministically dies at `all-libiberty
Error 139`.  The recursive sub-make (`make <~150 vars> all`) SIGSEGVs.
macOS crash report (~/Library/Logs/DiagnosticReports/make-*.ips) is
decisive:

* `EXC_BAD_ACCESS (SIGSEGV)`, `KERN_PROTECTION_FAILURE`,
  message "Could not determine thread index for stack guard region"
  → classic STACK OVERFLOW.
* Faulting backtrace: `make+311458` (vmaddr ~0x64C022) repeated 6+
  times — a function recursing on ITSELF until it hits the stack
  guard page.

Key facts:
* `LC_MAIN stacksize 0` → kernel gives the normal 8 MB main stack, so
  this is NOT a too-small-stack problem; it's UNBOUNDED recursion (a
  termination guard that never fires).
* A clean make handles small Makefiles + dotted prereqs fine; only
  libiberty's real (configure-generated) Makefile triggers the runaway
  recursion.
* Not reproducible with synthetic Makefiles, large var lists (200),
  or large environments (400) — needs libiberty's actual Makefile.

Most likely the self-recursing function is GNU Make's recursive
variable expansion (`variable_expand_string`/`expand`) or
`pattern_search`; a guard/loop-detection comparison is failing — quite
possibly a tcc-codegen issue in that specific comparison (consistent
with the earlier suspicion, now pinned to one runaway function rather
than "macros").

### NEXT TASK (loop)
1. Rebuild make keeping its symbol table (or build a symbol map) so
   the crashing function at vmaddr 0x64C022 can be named.
2. Reproduce the failing libiberty sub-make standalone (clean
   libiberty objects + the exact `make <vars> all` command), capture a
   fresh symbolized crash report.
3. Identify the self-recursing function + its termination guard; check
   whether tcc miscompiles that comparison (compare codegen vs a
   reference) and patch make or the codegen.

## Sharper evidence: recursive-variable expansion, MAKEINFO compounds

Reproduced the crash standalone in build/ (`make all-libiberty`),
even with NO extra command-line vars.  The failing rule is
`Makefile:9580 all-libiberty`, whose recipe spawns a child make for
libiberty; the CHILD make SIGSEGVs (stack overflow).

Critical tell: across recursion levels the child's MAKEINFO grows:
* level 1: `MAKEINFO=true --split-size=5000000`
* level 2: `MAKEINFO=true --split-size=5000000 --split-size=5000000`
* level 3: `... --split-size=5000000 --split-size=5000000 --split-size=5000000`

i.e. a recursively-expanded make variable is being re-appended /
re-expanded on each level instead of staying fixed.  Combined with the
self-recursion stack overflow at make+0x64C022, this strongly points
to GNU Make's recursive *variable expansion*
(`variable_expand_string`/`recursively_expand`) entering an unbounded
self-reference under our tcc-built make — NOT pattern_search.

Note: `make all` run *directly inside* libiberty/ works (exit 0); only
the parent-spawned child (inheriting MAKEFLAGS/MAKEOVERRIDES + the
gcc top Makefile's variable graph) loops.  So the trigger is the
inherited variable state, expanded by the gcc Makefile's machinery.

### Refined NEXT TASK (#72)
1. Symbolize make (build with -g + keep symtab, or build a vmaddr→name
   map) to confirm make+0x64C022 is in variable.c/expand.c.
2. Run the failing child libiberty make with `--debug=v` to see which
   variable expands without terminating.
3. Inspect that variable's recursion guard in
   recursively_expand_for_file / reference_variable; check for a
   tcc-miscompiled comparison (e.g. the `v->expanding` reentrancy flag
   used to detect self-reference).  The `expanding` guard is the prime
   suspect — if tcc miscompiles its set/clear/test, self-reference
   detection fails → infinite recursion.

## CORRECTION: crash is at target consideration (implicit-rule search), not var expansion

Ran the failing child libiberty make with `--debug=v`.  It crashes
immediately after:
  `Considering target file 'all'.`
  ` File 'all' does not exist.`
— i.e. during target/prerequisite + implicit-rule consideration for
the `all` target, BEFORE any deep recursive variable expansion.  So
the MAKEINFO `--split-size` compounding was a red herring (normal gcc
flag passing); the loop is back in the implicit-rule / pattern_search
path (consistent with the make+0x64C022 self-recursion).

Crucial differentiator:
* `make all` run directly in libiberty/ → exit 0 (no crash).
* The parent-spawned child `make <~150 BASE_FLAGS_TO_PASS vars> all`
  in libiberty/ → SIGSEGV considering 'all'.
So the trigger is the large inherited COMMAND-LINE VARIABLE set
changing how make considers/searches rules for 'all'.  (Synthetic
200-var tests did NOT trigger it, so it's specific vars/values, likely
ones that define or perturb suffix/pattern rules, e.g. the *_FOR_TARGET
or STAGE*_CFLAGS entries, or a value containing characters that make
treats as a rule.)

### NEXT TASK (#72) — concrete bisection
1. cd into a clean libiberty/, run `make <BASE_FLAGS_TO_PASS> all`
   verbatim → confirm standalone reproduction.
2. Bisect the ~150 command-line vars (binary search) to the minimal
   set that triggers the crash considering 'all'.
3. With the offending var(s) known, inspect pattern_search /
   try_implicit_rule for why that var's value causes unbounded
   recursion; compare tcc codegen of the recursion guard vs reference.

## Tight reproduction + open question (bounded-deep vs infinite)

One-line repro (no giant var list needed):
  `cd <clean libiberty build dir> && rm -f *.o && make alloca.o`
  → SIGSEGV.  `-d` shows it dies right after
  "Considering target file 'alloca.o' / File 'alloca.o' does not exist"
  → inside pattern_search for that .o target.

Even a single object target crashes; plain `make all` with NO extra
vars crashes.  So the command-line variables are NOT the trigger (that
was a wrong turn) — it's pattern_search on libiberty's .o targets.

Minimal synthetic pattern-rule Makefiles (`%.o: %.c`, `%.c: %.y`,
VPATH, source present/absent) all build fine on the clean make — so
the trigger is the SCALE/structure of libiberty's implicit-rule set,
not pattern rules in general.

Open question for the fix:
* Truly infinite recursion (a termination guard miscompiled by tcc), OR
* Bounded-but-deep recursion whose per-frame stack usage is much larger
  under tcc's naive codegen (no reg alloc, big locals) than under gcc,
  overflowing the 8 MB stack at a depth gcc handles fine.
  (Note: make built with -Dalloca=malloc, so pattern_search's alloca
  calls are heap, not stack — argues against per-frame bloat and FOR
  genuine unbounded recursion.)

### NEXT TASK (#72) — decisive instrumentation
1. Add a depth counter + fprintf to pattern_search (recursions param)
   in bake/sources … rebuild make via step 45.
2. `make alloca.o` in clean libiberty; observe whether depth climbs
   without bound (infinite) or hits a huge finite number (stack size).
3. If infinite: find the guard that fails (compare tcc codegen vs ref).
   If deep-finite: reduce frame size or raise stack.

## ✅ ROOT CAUSE FOUND AND FIXED (definitive)

The crash was **not** in make at all — not pattern_search, not implicit
rules, not macro evaluation. All earlier hypotheses above are
superseded.

**The bug: four 64-bit int↔float conversion helpers in our tcc libc
(`bootstrap/tinycc-sysv-libc.c`) recursed into themselves forever.**

Original (broken) definitions:
```c
double __floatundidf(unsigned long x) { return (double)x; }
long double __floatundixf(unsigned long x) { return (long double)x; }
unsigned long __fixunsdfdi(double x) { return (unsigned long)x; }
unsigned long __fixunsxfdi(long double x) { return (unsigned long)x; }
```
A `(double)(unsigned long)` cast is *lowered by tcc into a call to
`__floatundidf`* — so the body of `__floatundidf` called
`__floatundidf`, with no base case. Confirmed via relocation:
`__floatundidf`'s only `callq` carries `R_X86_64_PLT32 __floatundidf`.

When make built libiberty it performed a u64→double conversion (file
timestamp / numeric formatting path inside the libc), entered
`__floatundidf`, and stack-overflowed (EXC_BAD_ACCESS at the stack
guard page; crash report showed `make+<off>` repeating).

### How it was localized
1. Instrumented pattern_search depth → **0 calls** before the crash
   (with `fflush`), ruling out implicit-rule search entirely.
2. Built make 4.4.1 with system clang → built `alloca.o` fine. Same
   make version, same Makefile ⇒ a tcc/libc codegen bug, not make.
3. Disassembled the tcc-built make at the crashing offset: a tiny
   function that reloads its pointer arg and unconditionally calls
   itself. Matched it by shape to `__floatundidf` in
   `tinycc-sysv-libc.o`; confirmed by its self-referential relocation.

### The fix
tcc emits *inline* hardware conversions for **signed** 64-bit and all
32-bit casts (`cvtsi2sd` / `cvttsd2si`); only the **unsigned** 64-bit
casts lower to a libcall. So the four unsigned helpers are now
implemented via signed-64 casts + the standard shift/sticky-bit trick
(see `bootstrap/tinycc-sysv-libc.c`). The signed helpers
(`__floatdidf`, `__fixdfdi`) were always inline and are left as plain
casts.

Empirical cast→libcall map (verified with tcc-darwin-cc -c + objdump):
| cast | lowering |
|------|----------|
| (double)(int), (double)(unsigned), (double)(long) | inline |
| (long)(double), (int)(double), (unsigned)(double) | inline |
| (long double)(int/long), (long)(long double) | inline |
| **(double)(unsigned long)** | call __floatundidf |
| **(unsigned long)(double)** | call __fixunsdfdi |
| **(long double)(unsigned long)** | call __floatundixf |
| **(unsigned long)(long double)** | call __fixunsxfdi |

### Verified after fix
- Rebuilt libc (step 44): all four helpers show **0** self-call relocs.
- Rebuilt make (step 45): `make alloca.o` in the real libiberty tree
  → **exit 0**, produces `alloca.o`. (Only a cosmetic clock-skew
  warning from the epoch-returning time stubs.)
- This is the exact repro that had crashed throughout this whole arc.

gcc-4.6 all-gcc (step 48) re-run to confirm it clears libiberty: see
build log.

## gcc-10 roadmap (bake) — in progress

Goal: build gcc-10 from the seed.  gcc-10 is C++, so it needs a gcc-4.6
g++ + libstdc++ first.

Key insight: **gcc-4.6 itself is written in C** (GCC went C++-only in
4.8), so its C++ *front-end* cc1plus compiles from C sources via tcc —
the same proven path as step 48's cc1.  Do NOT port the Nix
phase44-cxx.sh: it hardcodes the clang HOST_CC_SOURCES=1 shortcut +
binutils as/ld + macho + SDK, none available to bake.  Instead extend
the bake-native step-48 pattern.

Planned bake steps (51+):
1. **51-gcc46-cxx-all** — rerun the step-48 configure/build but with
   `--enable-languages=c,c++` and target `all-gcc` (builds cc1plus +
   xg++).  Reuse step 48's env: tcc-darwin-cc, boot-ar/boot-ranlib,
   LC_ALL=C, config.cache fixtures.  Expected to behave like step 48.
2. **52-gcc46-libstdc++** — build libstdc++-v3 with the new g++ (via the
   phase36-style xgcc/bootstrap-as wrapper, but g++).  The big C++ unknown
   — this is the part prior attempts found slow; our tcc is ~6 s/file so
   it may be fine.  libsupc++ + libstdc++.
3. **53-gcc10-source / 54-gcc10-build** — fetch gcc-10 + gmp/mpfr/mpc/isl,
   build with gcc-4.6 g++ as host compiler (no clang).  Mirror gcc-10/
   source.nix + scripts/gcc-modern/bootstrap-gcc.sh, swapping host clang
   for our gcc-4.6 g++ and host as/ld for bootstrap-as + tcc link path.

Success: g++ compiles+runs a C++ program (step 51/52); then xgcc-10
compiles+runs a C program (step 54).

## gcc-10 progress — cc1plus blocked on hex2 OOM (2026-05-29)

Step 51 (gcc-4.6 c,c++) builds **all 320 gcc objects + cc1 (51MB) + xgcc**
via tcc, but the final **cc1plus link fails in hex2** with
`failed to allocate entry->name` (hex2_linker.c:140 — calloc NULL).

Ruled out:
* Disk/swap: fails with 18G free, 32GB RAM, ulimits unlimited.
* Mach-O __TEXT overflow: the two-tier large layout (42MB) is used; no
  "align target before current address" — text fits.
* Layout speed: two-tier (small default / large fallback) restored fast
  conftests (gmp/mpfr/mpc configure quick again).

Anomaly: hex2's `jump_tables` is a fixed 65537-bucket hash; per-label
entries are tiny. A small calloc failing implies either a huge label
count (cc1plus is ~1.3x cc1, which links fine — doesn't obviously
explain it) or a corrupt `length(scratch)`.  Suspect: `consume_token`
(hex2_linker.c:48) never writes a trailing NUL — it relies on
Clear_Scratch pre-zeroing; a long C++ mangled name could leave
`length(scratch)` reading stale bytes → calloc(huge).  UNCONFIRMED.

NEXT (focused debug, do fresh): reproduce the cc1plus link keeping
combined.M1 (intercept the tcc-darwin-cc wrapper's $tmp), then either
  (a) instrument storeLabel to print length(scratch) + a running label
      count + hex2 RSS, OR
  (b) test the 1-line fix `scratch[i]=0;` at end of consume_token (needs
      hex2 rebuilt from stage0, or a tcc-compiled hex2 for testing) and
      re-link cc1plus.
If hex2 genuinely can't scale to cc1plus-size C++ binaries, consider a
more memory-careful linker path for the large tier.

## gcc-4.6 c,c++ — cc1plus LINKS (brk fix); xgcc driver crashes (2026-05-29)

After the Darwin brk 512MB→1.75GB fix (M2libc unistd.c), step 51 now
builds **cc1 (51MB) + cc1plus (75MB, large layout) + xgcc** — the
cc1plus hex2 OOM is GONE.  all-gcc still "fails" only at the `specs`
target because the **xgcc driver itself segfaults at startup** (NULL
deref / KERN_INVALID_ADDRESS at 0x0; backtrace main→…→xgcc+212268).
The C-only xgcc (step 48) worked, so this is a tcc-codegen bug in the
*larger c,c++ spec tables* of gcc.c's driver init.

DON'T deep-debug the symbol-less xgcc.  bake already **bypasses the real
driver**: step 50 (phase37-driver.sh) generates a shell-script `gcc`
that invokes cc1 + the bootstrap-as directly.  Plan: build an analogous
**g++ wrapper around cc1plus** (+ a c,c++ `gcc` wrapper), so the broken
xgcc driver is irrelevant.  cc1plus is a working compiler (it links).

NEXT: (1) confirm cc1plus compiles a C++ TU to asm when invoked the way
the driver would (mirror phase37's cc1 invocation but cc1plus + the
C++ include paths); (2) generalize phase37-driver.sh (or a new step) to
emit a g++ wrapper; (3) libstdc++-v3 via that g++; (4) gcc-10 via gcc-4.6
g++.  If cc1plus/g++ runtime OOMs brk again, bump the 1.75GB region
(stay <2GB or widen __darwin_mmap length to long) + rebuild hex2 (step13).

## cc1plus VALIDATED as a working C++ compiler (2026-05-29)

Direct test: `cc1plus -quiet -I<sysroot> t.cc -o t.s` on a class with a
ctor + method → produced Mach-O asm with mangled symbols (__ZN1PC1Ei).
So the C++ FRONT-END works; only the xgcc *driver* is broken (bypass via
a g++ wrapper around cc1plus — see prior section).

Heads-up for the g++ wrapper's bootstrap-as: cc1plus emits C++-specific
Mach-O directives the current scripts/gcc46/phase36-bootstrap-as.c does
NOT yet translate — at least:
  .section __TEXT,__textcoal_nt,coalesced,pure_instructions  (coalesced
      text for template/weak/inline defs)
  .weak_definition <sym>
  .align 1   (already handled: .align N -> 2^N bytes)
Extend the C filter to map __textcoal_nt -> .text (or a coalesced
equiv tcc accepts), drop/translate .weak_definition, and handle any
__TEXT,__const_coal / __DATA,__datacoal_nt sections similarly.  Re-verify
byte-identity isn't required here (new directives), just that tcc's
assembler accepts the output and symbols resolve.

## C++ end-to-end VALIDATED via bake toolchain (2026-05-29)

A self-contained C++ program (class P{ctor; g()}; main returns p.g())
compiled + assembled + linked + RAN through the bake toolchain:
  cc1plus -quiet -I<sysroot> t.cc -o t.s    (gcc-4.6 C++ frontend)
  as-filter < t.s > f.s                      (phase36-bootstrap-as.c, C++-aware)
  tcc-darwin-cc -c f.s -o t.o                (assemble → ELF)
  tcc-darwin-cc t.o -o exe                   (link → Mach-O)
  ./exe → exit 42  ✓
No libstdc++ needed for this TU (no iostream/exceptions). Confirms the
g++-wrapper approach end-to-end; the broken xgcc driver is irrelevant.

NEXT: formalize a g++ wrapper (phase37-style) so gcc-10's build can call
`g++`; then libstdc++-v3 (where cross-TU weak-symbol coalescing in hex2
is the expected hard part); then gcc-10 via gcc-4.6 g++.

## g++ wrapper works — multi-file C++ links+runs (2026-05-29)

A focused g++ wrapper (saved as scripts/gcc46/gxx-bootstrap-wrapper.sh,
@PLACEHOLDER@ template) drives cc1plus + bootstrap-as + tcc-darwin-cc,
bypassing the broken xgcc driver.  Validated: separate compilation of a
two-file C++ program (b.cc calls helper() defined in a.cc) → a.o + b.o →
linked → exit 42.  Cross-TU symbol resolution works through the bake
linker for ordinary (non-weak) symbols.

NEXT: (1) bake step that substitutes the wrapper's paths and installs a
`g++` (and a c,c++ `gcc`) next to the gcc-4.6 cxx build; (2) libstdc++-v3
via that g++ — the hard part: cc1plus emits many WEAK/coalesced symbols
(templates/inlines) and the same symbol will appear in multiple TUs;
hex2_linker.c storeLabel will see duplicate labels.  Need hex2 to accept
duplicate labels (first-wins) OR the wrapper to dedup objects, OR
compile libstdc++ as one big TU.  (3) gcc-10 via gcc-4.6 g++.

## Weak-symbol cross-TU linking — NOT a blocker (2026-05-29)

Probed the feared hard problem directly: two C++ TUs both emitting the
same weak inline symbol (_Z6sharedv) compiled with target/gcc46-cxx/bin/g++
and LINKED without error → program ran, exit 42.  hex2_linker.c storeLabel
prepends each label to its hash bucket and GetTarget returns the latest,
so duplicate (identical) weak/coalesced defs are tolerated (last-wins).
=> libstdc++/gcc-10 C++ linking should not choke on template/inline
duplicates.  Big de-risk.

NEXT: build libstdc++-v3 (or go straight to gcc-10, providing libstdc++
headers it needs) via target/gcc46-cxx/bin/g++; then gcc-10 source+build
via gcc-4.6 g++.

## libstdc++ autotools configure is impractical with our toolchain (2026-05-29)

Ran libstdc++-v3/configure with CC=tcc-darwin-cc CXX=our g++: after ~50
min it had completed only ~12 autotools checks (stuck around "make
supports nested variables").  Every C++ conftest compiles via cc1plus
(75MB) and LINKS a 51MB Mach-O (the fixed-layout padding), and configure
runs hundreds — plus the shell/make probes themselves crawl.  Not viable
as-is.  Killed.

To finish gcc-10 we need ONE of:
  (A) a big toolchain SPEED fix — a per-link "dynamic" Mach-O layout so
      tiny conftests produce tiny/fast binaries (data vmaddr = round-up of
      actual text), instead of always padding to 17.8MB/46MB.  Would make
      all configures (libstdc++, gcc-10) tractable.  Sizeable change to
      tcc-darwin-cc + m1-to-hex2 (compute text size, emit a matching
      per-link Mach-O template).  Highest-leverage.
  (B) hand-roll libstdc++: write include/bits/c++config.h (+ os/cpu
      defines) by hand for x86_64-darwin, skip configure, build only the
      libstdc++/libsupc++ pieces gcc-10 links.  Intricate, fragile.
  (C) pre-seed a complete config.cache so configure skips all conftests
      (still pays the slow shell probes, but maybe tractable).

RECOMMEND (A) — the dynamic layout also retroactively speeds every gcc
configure.  This is the real blocker between "working from-seed g++" and
"gcc-10".

## SPEC: dynamic per-link Mach-O layout (chosen 2026-05-29) — implement fresh

Goal: stop padding every binary to a fixed 18MB/46MB; size each binary's
__TEXT to its actual code so conftests are tiny/fast.  Unblocks libstdc++
+ gcc-10 configures and speeds all gcc configures.  Replaces the two-tier
small/large layout in tcc-darwin-cc{,-bash3}.sh.

How linking works today (wrapper): build combined.M1 (code, then ':ELF_data'
then ':HEX2_data' then data); m1-to-hex2 --base-address 0x600400
--align-label ELF_data=DATA_VMADDR pads code up to DATA_VMADDR at the
':ELF_data' token, emits data → combined.hex2; hex2 --base-address 0x600000
-f <MACHO-template> -f combined.hex2 -o out (template = Mach-O header+load
commands for 0x600000..0x600400 with segment vmaddr/vmsize/fileoff baked
in); dd pads file to linkeditOffset.  Template fields (LE 8-byte) at lowdata
lines NR 10/11/15/19/20/24/25 = __TEXT vmaddr/vmsize, __TEXT fileoff/
filesize, __text sect addr/size(=vmsize-0x400), __DATA vmaddr, __DATA
vmsize/fileoff, __LINKEDIT vmaddr/vmsize(0x1000), __LINKEDIT fileoff.
Relationships (verified): data_vmaddr=0x600000+text_vmsize; data_fileoff=
text_filesize=text_vmsize; linkedit_vmaddr=data_vmaddr+data_vmsize;
linkedit_fileoff=data_fileoff+data_vmsize=linkeditOffset.

Implementation:
1. m1-to-hex2.c: add `--auto-data-align` (or treat --align-label ELF_data=0
   as auto).  At the ':ELF_data' token, set target = round_up(address,
   0x10000) instead of a fixed lookup; pad to it; remember DATA_VMADDR=
   target.  At EOF remember DATA_END=address.  Print "DATA_VMADDR=0x..
   DATA_END=0x.." to stderr (or a sidecar -o.meta file).  Keep the old
   fixed --align-label path for compatibility.
2. wrapper: run m1-to-hex2 in auto mode; capture DATA_VMADDR + DATA_END.
   Compute: text_vmsize=DATA_VMADDR-0x600000; data_vmsize=round_up(
   DATA_END-DATA_VMADDR,0x10000); then the 7 fields.  LE-encode each via a
   shell helper (for i in 0..7: byte=(v>>(8*i))&255; printf '%02x ').
   Generate the per-link template by awk-substituting lowdata (move the
   step-44 awk into the wrapper, parameterized).  Run hex2; dd to
   linkeditOffset=data_fileoff+data_vmsize.
3. Drop the small/large two-tier branch + the two static templates (step
   44 / darwin-cc.nix) once dynamic works; keep lowdata as the base.
4. VERIFY CAREFULLY (a wrong byte breaks ALL linking): hello (exit 42) and
   a re-link of cc1plus (the 75MB binary) must both work; small binaries
   should now be a few-hundred-KB, not 51MB.  Then re-run libstdc++
   configure (should be fast now).

RISK: delicate Mach-O byte math; test hello + cc1plus before trusting.

## Dynamic-layout impl note: M2-Planet operator constraints (2026-05-29)

m1-to-hex2.c (compiled by M2-Planet/M2-darwin, NOT tcc — bake step 43)
uses ONLY comparisons + add/subtract; it avoids >> << & | ~ / % (the
file header warns M2-Planet codegen is unreliable for some constructs on
Darwin).  So the dynamic-layout additions to m1-to-hex2.c must:
  - round_up(address,0x10000): avoid &/~ — and verify M2-Planet supports
    / and * first (the file never uses them). Safe fallback without /,%,&:
    keep a running page boundary while emitting, or precompute via a
    subtract-loop.  EASIEST: empirically test whether M2-darwin compiles
    `/`, `%`, `&`, `>>` with a tiny probe before relying on them.
  - hex-report of DATA_VMADDR/DATA_END to stderr: nibble extraction needs
    /16 or >>4 — verify support, else build the value as decimal (fputs
    an int via repeated /10) and have the wrapper read decimal, OR emit
    via the existing hex_char with a /-based nibble loop.
DO THIS FRESH with empirical M2-Planet operator testing — a wrong codegen
assumption here silently corrupts every linked binary. The wrapper side
(LE-byte template gen) is plain bash and lower-risk.

## RESOLVED: dynamic per-link Mach-O layout (2026-05-29, commits a322756 + 4b6d814)

DONE and verified on both ends of the size range:
- m1-to-hex2.c `--auto-data-align`: data target = round_up(address,0x10000)
  (computed with /,*,%,& — M2-darwin DOES support them, hex2_linker.c uses
  them; m1-to-hex2 just never did). Reports `DATA_VMADDR=.. DATA_END=..`
  hex to stderr via a /16-recursive fput_hex.
- wrapper (tcc-darwin-cc-bash3.sh): runs auto mode, captures DATA_VMADDR/
  DATA_END, computes 8 segment fields, LE-encodes via `le8`, awk-substitutes
  lowdata at NR 10/11/15/19/20/21/24/25, runs hex2, dd-pads to linkeditOffset.
- THE BUG that cost a cycle: __DATA *filesize* (template line 21, NR==21)
  was NOT being substituted — it inherited lowdata's hardcoded 0x2000000
  (32MB). For small binaries that's > the file size, so the kernel SIGKILL'd
  them on exec ("filesize ... past end of file" in otool -l). Fix: NR==21
  field1 = data_vmsize (keep prot bytes "03 00 00 00 03 00 00 00").
- Step 44 now just `cp`s lowdata; old small/large template generation removed.
- VERIFIED: hello.c -> 128KB, exit 42 (was 51MB). cc1plus relinked 75MB->37MB,
  runs (`cc1plus -version` => GNU C++ (GCC) 4.6.4), no past-end-of-file.

TODO (Nix consistency, lower priority — bake path unaffected): port the same
dynamic layout into scripts/tinycc/tcc-darwin-cc.sh + tinycc/darwin-cc.nix
(they still have the old two-tier static templates).

NEXT (gcc-10 path): libstdc++ configure should be fast now -> c++config.h ->
wire headers into g++ wrapper -> build libstdc++ pieces -> gcc-10 all-gcc.

## ROOT CAUSE: dynamic layout crashed large binaries (2026-05-29, fix ab92310)

After the dynamic layout landed, hello/conftests worked but cc1/cc1plus
SIGSEGV'd (EXC_BAD_ACCESS at 0x8200024) on real compilation. Long bisect:
ruled out layout size (FORCE_LARGE crashed), cache (cleared, still crashed),
wrapper combine path, m1-to-hex2 (pre-auto-data-align rebuild still crashed).
Decisive test: relinked the known-good cc1 at its exact proven config with
the GENERATED template and `cmp` vs the original — the ONLY header diff was
at byte 0xd1: my __text SECTION vmaddr = 0x600200, original = 0x600400.

Bug: wrapper n15 used `le8 6291968` (0x600000 + 512) instead of
`le8 6292480` (0x600000 + 0x400 header). The 512-byte section shift was
harmless for tiny binaries but corrupted section-relative addressing in
large ones. Fixed → relinked cc1 byte-identical to original; cc1 (37MB) and
cc1plus (38MB) compile via pure dynamic path; g++ C++ smoke test exits 42.

Lesson: verify generated Mach-O templates byte-for-byte against a known-good
reference, not just "it loads + tiny test runs".

gcc-4.6 C and C++ front-ends now build+run from seed with the fast dynamic
layout. NEXT: libstdc++ (configure fast now) -> gcc-10.

## gcc-10 path progress + SSE assembler blocker (2026-05-30)

Toolchain bugs fixed+committed this session (all prerequisites for gcc-10):
- Dynamic Mach-O layout n15 __text section vmaddr 0x600200→0x600400 (ab92310)
  — was crashing all large binaries (cc1plus etc.).
- Multi -I include search (8969290): tcc libc open() now translates -errno→
  -1/errno (was a raw stub); gcc incpath.c dedup by ->name not stat dev/ino
  (tcc stat unreliable); g++ wrapper drops -W*.
- g++ wrapper: -isystem $SYSROOT (for #include_next), output defaults to
  basename.s/.o (EH-model probe), wire-in pending.
- C++ header guards: stdbool.h `#define bool int` now #ifndef __cplusplus
  (was corrupting bool→int, numeric_limits<bool>==<int>); time.h includes
  stddef.h for size_t.
- as-filter: .mod_init_func/.mod_term_func→.data, skip __gcc_except_tab.

libstdc++ status: gcc-4.6's OWN libstdc++ (target/work/libstdcxx46), NOT
gcc-10's (gcc-4.6 can't compile C++17). Configures in 47s. libsupc++.a BUILT.
make -k: 114 .lo built; only ~6 FLOAT files fail (complex_io, globals_io,
locale, math_stubs_float/long_double) on SSE/x87 opcodes.

Build-dir artifacts needed (codify into a libstdc++ bake step):
- target/gcc46-darwin-bootstrap-src/gcc/gthr-.h = copy of gthr-single.h
  (standalone configure leaves glibcxx_thread_h empty).
- sysroot unwind.h (copied from gcc build include/).
- libstdc++ configure flags: --disable-shared --disable-libstdcxx-pch
  --disable-multilib --enable-threads=single --enable-cstdio=stdio,
  CPPFLAGS=-isystem <sysroot>.

### BLOCKER: tcc assembler lacks scalar SSE float instructions

Decisive test: `g++` on `double mul(double a,double b){return a*b+1.5;}`
fails — `unknown opcode 'movsd'`. cc1plus emits movsd/mulsd/addsd/cvttsd2si/
movq for doubles; tcc-darwin-cc's assembler rejects them. Because gcc-10's
compiler uses double in many places AND the build path is cc1plus→asm→
tcc-assembler (unlike gcc-4.6 which was built by tcc-compiles-C-directly,
never going through gcc-emitted-SSE-asm), THIS BLOCKS gcc-10.

Fix: add SSE float DEF_ASM_OP entries to vendor/tinycc-bootstrappable/
i386-asm.h. It already has MMX/SSE-integer (movd, movq, packssdw, padd*) and
the OPT_SSE operand type, but is MISSING scalar/packed FLOAT: movss, movsd
(SSE form 0xf20f10/11), movaps/movapd, addss/addsd, subss/subsd, mulss/mulsd,
divss/divsd, cvtsi2ss/sd, cvtss2sd/cvtsd2ss, cvttss2si/cvttsd2si, comiss/sd,
ucomiss/sd, andps/andpd, orps, xorps, pxor (have?), sqrtss/sd, fisttp{s,l,ll}.
Copy encodings from upstream tinycc i386-asm.h. Then rebuild the tcc chain
(steps ~23-41 tinycc-boot1/2/3) and verify it self-hosts + assembles movsd.
This is the critical path to gcc-10.

## MILESTONE: gcc-4.6 libstdc++ WORKS (2026-05-30)

std::string/std::vector program compiles+links+RUNS (exit 41) via the
chain-built g++. Key fixes that got here (all committed):
- tcc assembler: scalar SSE float ops (x86_64-asm.h) + hex immediates (libc
  strtol 0x prefix). DON'T add more opcodes — mes-m2 bootstrap overflows.
- as-filter (phase36-bootstrap-as.c): CRITICAL skip_section reset bug — it
  required trailing ws so bare `\t.text\n` never reset the skip after a
  __gcc_except_tab/__eh_frame, truncating ALL code after the first exception
  table in every C++ object (stdexcept.o was 2404B!). Fixed via dir_eol.
  Also: .private_extern dropped, .mod_init_func/.mod_term_func→.data,
  __gcc_except_tab skipped.
- g++ wrapper: -mno-sse3 (avoid SSE3 fisttp), -isystem for #include_next,
  output defaults basename.s/.o, wired libstdc++ -I + .a link.
- bootstrap headers: stdbool/time.h C++ guards, unwind.h shipped.
- tcc libc: _Unwind_* stubs (EH unsupported but must link),
  __stdinp/__stdoutp/__stderrp (Darwin stdio symbols).

libstdc++ artifacts: target/work/libstdcxx46/libstdc++.a (2MB) +
libsupc++/.libs/libsupc++.a (384KB), wired into g++ wrapper. 3 float/locale
files excluded (c++locale, inst, math_stubs_float — need SSE3, gcc-10
doesn't need them).

NEXT: gcc-10 — configure target/gcc10-source + make all-gcc with our g++
-std=gnu++0x -mno-sse3. Likely final hard problem: global ctors don't run
(.mod_init_func→.data) so gcc-10 static init is dead → crt1 must call them.

## gcc-10 build IN PROGRESS (2026-05-30)

gcc-10 CONFIGURES (52s, --enable-languages=c, our g++ as CXX). make all-gcc
builds the in-tree math libs first. gmp BUILDS OK. mpfr 4.2.2 is the current
blocker:
- long-double-format probe returns 'unknown' with tcc → preseed mpfr/+mpc/
  config.cache: mpfr_cv_c_double_format=IEEE-littleendian,
  mpfr_cv_c_long_double_format=IEEE-littleendian (tcc long double == 64-bit
  double), mpfr_cv_gcc_float128=no, mpfr_cv_fp_nan_inf=yes.
- After forcing re-configure, mpfr now fails "C preprocessor -E fails sanity
  check" — tcc-darwin-cc -E doesn't satisfy autoconf AC_PROG_CPP (likely
  doesn't error on a nonexistent #include). The FIRST configure run passed CPP
  (inherited parent cache). Fix options: preseed ac_cv_prog_CPP / the CPP
  sanity result, OR make tcc -E error on missing headers, OR don't force a
  full re-configure (place caches before the top configure like step 51).

REMAINING to gcc-10: mpfr+mpc+isl configure/build (cache fixtures for tcc),
then gcc proper (cc1/xgcc — gcc-10 C++11 compiled by gcc-4.6 g++ -std=gnu++0x;
unknown if pervasive C++11 walls), then GLOBAL CTORS don't run (.mod_init_func
→.data → crt1 must call them). Build dir: target/work/gcc10-all-gcc/build.

## gcc-10 build-libcpp: tcc can't emit REX.W for 64-bit SSE cvt (2026-05-30)

Progress: build-libcpp C++ compiles (charset/mkdeps built) after C++-compat
header fixes: sys/types.h guards wchar_t (#ifndef __cplusplus); stdarg.h
branches on __TINYC__ (tcc __va_arg form vs gcc __builtin_va_* form). Earlier
walls cleared: config.site depmode pin, mtime flatten, g++ wrapper .c sources +
-MD/-MF forwarding to cc1plus, as-filter drops .constructor/.destructor.

HARD BLOCKER at symtab.o: gcc emits cvttsd2siq/cvttss2siq/cvtsi2sdq (64-bit SSE
int<->double, forced by -mno-sse3). tcc's assembler:
  - does NOT know the q-suffixed mnemonic (unknown opcode 'cvttsd2siq'); AND
  - even the unsuffixed form emits NO REX.W: `cvtsi2sd %rax,%xmm0` and
    `cvtsi2sd %eax,%xmm0` both assemble to `f2 0f 2a c0` (32-bit!) — verified
    by od. `cvttsd2si %xmm0,%rax` likewise `f2 0f 2c c0`. So stripping the q in
    the as-filter would silently produce WRONG 32-bit conversions.
Normal 64-bit ops DO get REX.W (addq %rax,%rbx -> 48 01 c3), so the REX path
works generally — it's specific to these SSE cvt instructions.

Root-cause dig: x86_64-asm.h HAS the OPC_48 REX.W ALT entries (OPT_REG64) for
cvtsi2sd/ss + cvttsd2si/ss; staged tinycc-mes-src == vendor; OPC_48=0x200 fits
uint16_t instr_type; O()/T() macros preserve OPC_48; asm_parse_reg types %rax as
OP_REG64. By source reading the OPC_48 ALT SHOULD match %rax and set rex64=1
(i386-asm.c:911), yet the live binary doesn't. Unresolved why — needs either a
fresh chain rebuild (to test if binary is somehow stale) or a real i386-asm.c
fix. NB active tcc binary mtime (05-30 06:09) postdates the asm.h commits.

Two fix paths (both weighty):
  (A) Fix tcc + rebuild chain. build.sh does rm -rf target (WIPES gcc-10
      progress). Re-running steps 22..44 manually risks the mes-m2 step-23
      overflow (staged source still carries the 5 fisttp entries; re-stage from
      vendor first to drop them). Correct + general if it works.
  (B) as-filter raw-byte emission for the 4 q-suffixed cvt mnemonics with a
      real ModRM/SIB/disp encoder (chain-built C). No rebuild, no overflow, but
      encoder bugs => silent gcc-10 miscompiles. Mitigate by validating every
      operand form's bytes against the host assembler (clang/as) in a test
      battery before trusting it. Operand forms seen: %xmmS,%rD (reg,reg) and
      mem,%xmm (e.g. -8(%rbp)).
Recommendation: (B) — lowest blast radius, fully autonomous, validatable.

## UPDATE: boot3 rebuild CONFIRMS the cvt REX.W bug is a miscompilation (2026-05-30)

Rebuilt tcc-boot3 from current staged source via steps 41,42,44 (driver
/tmp/tcc-rebuild.sh; uses existing tcc-self/boot0, NO mes-m2/step-23, so no
overflow risk). Rebuild succeeded (hello->42, sysroot header fixes intact).
But the freshly-built boot3 STILL emits `f2 0f 2a c0` for `cvtsi2sd %rax,%xmm0`
(== %eax, NO REX.W). cvttsd2si likewise.

The i386-asm.c source is provably correct: the OPC_48 OPT_REG64 ALT for cvtsi2sd
must match %rax (OP_REG64=8 rejects the REG32 template at line 832) and force
rex64=1 (line 911); even matching the 32-bit template, alltypes&OP_REG64 (line
913) would set rex64=1. Yet the built binary does neither. Conclusion: the
bootstrap tcc (tcc-self, mes-m2-derived) MISCOMPILES the assembler's
template-matching / rex64 logic for this case — not fixable at the asm source
level without chasing the codegen bug. Backup of the working tcc at
/tmp/tcc-backup/ (current rebuilt boot3 behaves identically, kept in place).

DECISION FINAL: path (B) as-filter raw-byte encoder for the 4 q-suffixed cvt
mnemonics. Uniform: ModRM.reg = dest(op1) regnum, ModRM.rm = src(op0). Prefix
f2(sd)/f3(ss), opcode 2a(cvtsi2*)/2c(cvtt*2si), REX always has W; +R if reg>=8,
+B/+X from rm base/index. Validate every operand form vs host `as`/clang.

## gcc-10 GCC-PROPER: toolchain MISCOMPILES gengtype (flex lexer) (2026-05-30)

Cleared the whole generator-link phase: g++ wrapper now passes .a archives to
tcc (build-libiberty links); getopt.h got an extern "C" guard (gengtype's
getopt_long was C++-mangled); cleared a stale non-exec genmodes. genmodes builds
+runs (insn-modes generated); gengtype builds+runs.

HARD WALL: `build/gengtype` (our toolchain) aborts at runtime:
  gengtype: Internal error: abort in type, at gengtype-parse.c:1013
  (gcc_assert(nested) in the TYPEDEF case)
Diagnostic print of lexer_line shows the offending token is at
libcpp/include/line-map.h:147 — which is INSIDE a /* */ comment (ASCII-art
table). A TYPEDEF token reported mid-comment means gengtype's flex-generated
lexer (gengtype-lex.c) is mis-tokenising: it is MISCOMPILED. The build compiles
it with NO -O flag (-g -std=gnu++0x -mno-sse3 only), so this is a baseline
codegen miscompilation, not an optimiser bug. Suspect the hand-rolled as-filter
mistranslating, or tcc mis-assembling, some instruction the flex DFA needs
(cc1plus 4.6 itself is mature/unlikely). Repro: cd build/gcc &&
./build/gengtype -S <srcdir> -I gtyp-input.list -w /tmp/x.state. Host build of
gengtype to confirm-by-contrast stalls on libc++/system.h header ordering.

IMPLICATION: if a flex lexer miscompiles at -O0, gcc-10's cc1/cc1plus (vastly
larger C++) will almost certainly miscompile too -> xgcc-10 would be unreliable
even if it links. The gcc-4.6 -> gcc-10 direct jump via this from-seed toolchain
may be INFEASIBLE without either (a) pinning+fixing the specific as-filter/tcc
miscompilation (hard: needle in a big C++ haystack), (b) an intermediate gcc
(4.7/7) that our gcc-4.6 CAN build correctly and which can then build gcc-10, or
(c) accepting a host-built gengtype as a bootstrap impurity purely to probe
whether cc1 also miscompiles. DECISION NEEDED.

## gcc-10 gengtype miscompile: pinning attempt (2026-05-30)

Compiled gengtype-lex.c → asm via cc1plus, ran it through the as-filter, and
compared. Findings:
- The as-filter drops ZERO instructions. Every transform in this file is
  accounted for and correct: cltq→.byte 48,98 (35x), salq→shlq (106x, same
  opcode), movq X@GOTPCREL(%rip),%r→leaq X(%rip),%r (9x GOT relax). insn-ish
  count 3229 in → 3194 out, fully explained by cltq→.byte.
- So the miscompile is NOT the as-filter dropping/mistranslating; it's a subtle
  tcc mis-ENCODING of a pass-through instruction (or cc1plus codegen, or libc).
- Pinning the exact instruction by diffing tcc(ELF) vs clang(Mach-O) objects of
  the SAME as-filter output is INTRACTABLE: the two assemblers lay out .text
  differently (sizes 7128 vs 6784 bytes; diverge at byte 0), so there's no
  alignment to isolate a single bad encoding. Host-build of full gengtype for
  contrast also blocked (libc++/system.h header ordering under clang).

CONCLUSION: confirmed miscompile, not pinnable with assembler-diff in reasonable
effort. Need a behavioral isolation (run the tcc-built lexer on a tiny input vs
a host reference) or a strategic pivot. Escalating to user for direction.

## BREAKTHROUGH: gengtype miscompile is in TCC's ASSEMBLER, not cc1plus (2026-05-30)

Built gengtype from the SAME cc1plus output two ways:
- cc1plus (gcc-4.6) → as-filter → TCC  : aborts (miscompiled).
- cc1plus (gcc-4.6) → CLANG assembler  : RUNS, writes 1.27MB gtype.state. CORRECT.
(Host build recipe: cc1plus -S each gengtype*.c/errors.c with the libstdc++ +
build -I/-D flags → /tmp/cg-*.s; clang -target x86_64 -c those → Mach-O .o;
host libiberty built by compiling build-libiberty's 84 members with clang into a
Mach-O .a (getopt1.c needs -std=gnu89); + /tmp/cg-shim.c providing version_string
/bug_report_url and the *_unlocked stdio wrappers macOS lacks. Link, run via
Rosetta.)

CONCLUSION: the gcc-4.6 COMPILER (cc1plus) correctly compiles gcc-10 gengtype.
The miscompile is a TCC ASSEMBLER bug — a specific instruction tcc mis-encodes
(we already proved the as-filter drops/rewrites nothing wrongly here). This is
the SAME class as the cvt REX.W bug and is FIXABLE via an as-filter raw-byte
rewrite once pinned. And now there's a clean reference: diff clang-assembled vs
tcc-assembled output of the SAME cc1plus .s (e.g. /tmp/cg-gengtype-lex.s) to
find the bad encoding. FEASIBILITY OUTLOOK IMPROVED: not a compiler-codegen
wall, just another tcc assembler bug to pin+fix.

Per user: install the clang-assembled gengtype (documented impurity) ONLY to get
past s-gtype and probe whether cc1 (our full toolchain incl tcc) also breaks.

## ROOT CAUSE CORRECTED: it's a .bss LINKER bug, NOT a tcc assembler bug (2026-05-30)

The "tcc assembler miscompile" framing was WRONG. Real root cause: the bake link
pipeline (elf64-to-m1 / m1-to-hex2 / hex2 / tcc-darwin-cc Mach-O layout)
mishandles .bss for objects produced via the g++ path (cc1plus → as-filter →
tcc). 5-LINE REPRO:
  static int x; static void s(void){x=8;} int main(){s();printf("%d\n",x);}
  -> g++ wrapper:  prints 0  (WRONG)
  -> tcc-darwin-cc (as C): prints 8  (CORRECT)
V5 (two static ints a,b; s(){a=7;b=8;} print a,b) -> "0 7": a 4-byte SHIFT — the
.bss symbol addresses resolve inconsistently between store and load sites.

Evidence it's the LINKER not the assembler:
- tcc-assembled object is CORRECT: .bss size = 8, _ZL1a@0 _ZL1b@4, store/load
  carry proper R_X86_64_PC32 relocs to the symbols (objdump -dr).
- Failing g++-path binary: __DATA vmsize == filesize (0x10000) — NO extra vm
  space reserved for the NOBITS .bss. tcc's own C codegen path works (its .bss
  handling differs from the assembler's .skip-reserved .bss).
- Only initialized .data works (static int x=8 -> 8); every BSS form fails
  (static/global, same/cross function).

WHY UNSEEN BEFORE: gcc-4.6's cc1 is C, built via tcc's C path (BSS ok). gcc-10's
generators (genmodes/gengtype) and cc1/cc1plus are C++, built via the g++ path
(cc1plus+as-filter) which hits the .bss bug. So EVERY gcc-10 generator that uses
global/static BSS miscompiles (genmodes bits_per_unit=0, gengtype lexer abort).

THIS IS THE FIX TO MAKE: the bake link pipeline must reserve runtime vm space
for .bss (NOBITS) — extend __DATA vmsize beyond filesize by the .bss size, and
ensure .bss symbol addresses are consistent. Likely in tcc-darwin-cc's dynamic
Mach-O layout (task #73) and/or elf64-to-m1's .bss handling. Once fixed, gengtype
+genmodes+cc1 all build correctly from-seed (no clang impurity needed). Repro
files: /tmp/v{1..5}.c, /tmp/tb.s (cc1plus asm), /tmp/tb.f.s (as-filter out).

## EXACT ROOT CAUSE (confirmed): elf64-to-m1 drops the RELA addend on cross-section PC32 (2026-05-30)

SMOKING GUN (objdump -d /tmp/v4, from `static int x; s(){x=8;} main(){print x}`):
  STORE  6006eb: c7 05 17 f9 00 00 08 00 00 00  movl $0x8, ...(%rip)  ## 0x61000c
  LOAD   600700: 8b 05 02 f9 00 00              movl ...(%rip), %eax  ## 0x610008
x lives at 0x610008 (where LOAD reads). STORE targets 0x61000c = x+4. The store
is 4 bytes HIGH. Loads (8b, no trailing imm) are correct.

WHY: `movl $imm, sym(%rip)` = `c7 05 [disp32] [imm32]`. The PC-rel disp must be
S - rip where rip = END OF INSTRUCTION = end of imm32. But hex2's `%sym` computes
S - (here+4) = S - end-of-disp-field = S - (rip-4). So the disp is +4 too high
→ store target +4. The ELF RELA addend for this reloc is -8 (encodes the trailing
4 imm bytes); elf64-to-m1 emits a plain `%sym` (assumes addend -4) and DROPS the
extra -4. elf64-to-m1.M1 header line 33 literally says: "R_X86_64_PC32 (2) →
computed disp if same-section, else %sym, +4" — the cross-section `%sym` branch
ignores the addend.

Affects ANY instruction with a rip-relative memory operand AND a trailing
immediate: movl/movq/movw/movb $imm,sym(%rip); addl/cmpl/orl/andl $imm,sym(%rip);
etc. (addend -5/-6/-8 for imm8/imm16/imm32). Pervasive in gcc-10 C++ (global
initializers/flags). gcc-4.6 C (cc1) used GOTPCREL stores (addend -4, mov→lea
mutation) so it never hit this; gcc-10 generators use direct rip-relative stores.
V5 "0 7" = two stores each +4 high (a's 7 lands in b's slot, etc).

THE FIX (elf64-to-m1.M1, tools/elf64-to-m1.M1, hand-written M1 asm, 3499 lines):
in the R_X86_64_PC32 (and PLT32) cross-section `%sym` branch, apply the ELF
addend: the emitted 32-bit value must be S + A - P, but hex2 `%sym` gives
S - P - 4, so an extra (A+4) is needed. For the trailing-imm case A=-8 → extra -4.
Options: (a) make elf64-to-m1 detect addend != -4 and bake the (A+4) adjustment
(needs a hex2 mechanism to express `%sym + k` — check if hex2/M1 supports an
addend after %label, e.g. `%sym+N` or a follow-up); (b) if no hex2 addend
support, emit the disp via the GOTPCREL-style mov→lea + register path for these
stores; (c) as-filter rewrite of `<op> $imm, sym(%rip)` → load addr to a scratch
reg (lea, disp at instr end so correct) then `<op> $imm, (%reg)` — but scratch
reg liveness is a hazard. Prefer (a). Repro: /tmp/v4.c (→ should print 8),
/tmp/v5.c (→ "7 8"), and a multi-imm-size battery (imm8/16/32, movb/movw/movl/
movq, addl/cmpl). Validate vs clang. Then rebuild genmodes (real) → BITS_PER_UNIT
(8), gengtype runs, remove the clang-gengtype impurity, resume full build.

## THE FIX (mechanism found): elf64-to-m1 RELOC_pc32_label + hex2 `%sym>base` (2026-05-30)

Exact bug location: tools/elf64-to-m1.M1, label :RELOC_pc32_label (~line 1535).
The SAME-section PC32 branch (line 1520) correctly computes
disp = sym_value + r_addend - r_offset. The CROSS-section branch (1535-1550)
emits a plain `%sym` (advance 4) and IGNORES r_addend — so trailing-immediate
stores (r_addend=-8) land +4.

hex2 already supports a custom-base reference: `%target>baselabel` →
displacement = target - baselabel (hex2_linker.c storePointer line 351, the '>'
separator). Default `%sym` uses base = ip+4 (line 325/348).

FIX: in the cross-section PC32 branch, when r_addend != -4, emit
`%sym>L<n>` instead of `%sym`, then the instruction's trailing bytes, then define
`:L<n>` at the instruction-end output position. The instruction end =
r_offset - r_addend (for r_addend=-8 that's r_offset+8 = after disp32+imm32).
Then hex2 computes sym - instruction_end = correct rip-relative disp for ANY
trailing-immediate size (imm8 addend -5, imm16 -6, imm32 -8). Keep plain `%sym`
when r_addend == -4 (backward compatible; that's base = r_offset+4 = ip+4).
NB elf64-to-m1 emits .text byte-by-byte and tracks output position, so it can
place `:L<n>` when it reaches output offset (r_offset - r_addend). Needs unique
per-reloc label names (counter). This is a LOCALIZED M1-asm change, NO hex2
rebuild, NO chain rebuild beyond re-running step 30 (elf64-to-m1) — but step 30's
output is used by the whole link pipeline, so after fixing, re-run step 30 to
rebuild bake/target/bin/elf64-to-m1, then the tcc-darwin-cc link uses it.

ALTERNATIVE (if M1 editing too hard): add `%sym+N` integer-addend support to
hex2_linker.c storePointer (clean C change) then emit `%sym+<r_addend+4>` — but
that rebuilds hex2 + everything downstream (riskier).

VALIDATE after fix: /tmp/v4.c→8, /tmp/v5.c→"7 8", plus a battery of movb/movw/
movl/movq/addl/cmpl $imm,sym(%rip) vs clang. Then rebuild REAL genmodes (rm
impure build/gcc/build/gengtype + build/genmodes), verify BITS_PER_UNIT(8) +
gengtype runs, remove clang impurity, resume `sh bake/scripts/gcc10-resume-make.sh`.

## EXACT ARITHMETIC + FIX OPTIONS: tcc puts imm-adjust in FIELD, RELA uses ADDEND (2026-05-30)

Tested tcc-darwin-cc -c on movl/movb/load to rip-relative .bss syms (objdump -dr):
  movl $imm,sym(%rip) [c7 05, imm32 trailing]: field=-4, RELA addend=-4 → needs -8
  movb $imm,sym(%rip) [c6 05, imm8  trailing]: field=-1, RELA addend=-4 → needs -5
  movl sym(%rip),%eax [8b 05, no imm]:         field= 0, RELA addend=-4 → -4 (ok)
PATTERN: tcc's i386-asm.c fixup (line 1131-1133: add32le(data+pc-4, pc-ind))
correctly writes -(imm_size) into the disp32 FIELD, and gen_addrpc32 puts the
base -4 in the RELA ADDEND (greloca ... R_X86_64_PC32, c-4). For ELF RELA the
linker uses the ADDEND and OVERWRITES the field — so the field's imm-adjust is
LOST. TRUE effective addend = RELA_addend + field_value (= -4 + -(imm_size)).
elf64-to-m1 reads only [rdx+16] (RELA addend = -4) → drops the field → store +4.

elf64-to-m1 ALREADY adds +4 for PC-rel types (line 1421-1432, r9 = r_addend+4),
and the cross-section branch emits a synth label at sym+r9 (so a non-zero
effective addend already works via synths). It just needs r9 = r_addend +
FIELD_VALUE + 4 (currently missing the field). Same for the same-section disp
(line 1520: sym_value + r_addend - r_offset → must add field too).

FIX OPTION A (elf64-to-m1.M1, localized, no tcc rebuild): in RELOC_check_match
after computing r9 (line ~1422), for PC-rel types add the signed 4-byte field
value read from text_buf[r_offset] (text_buf ptr at [rbp-?], r_offset in rcx)
into r9. Also add field to the same-section disp (line 1523). Then re-run
bake/steps/30-elf64-to-m1.sh. Tedious M1 asm but isolated.
FIX OPTION B (tcc ELF writer, cleaner C, but rebuilds tcc chain steps 41/42/44):
make tcc fold the disp32 field into the RELA addend when writing .rela (so the
emitted addend = -8/-5 directly). Look in tccelf.c put_elf_reloca / the relocate
path; then re-stage (step 22 from vendor) + rebuild boot1/2/3 (steps 41/42/44,
uses existing tcc-self, NO mes-m2). Risk: changes tcc behavior broadly.
RECOMMEND A (localized). Validate: /tmp/v4.c→8, /tmp/v5.c→"7 8", battery
movb/movw/movl/movq/addl/cmpl $imm,sym(%rip) vs clang. /tmp/rip.s is a minimal
asm repro (movl/movb/load to foo/bar bss).

## REFINED FIX PLAN: synth approach fails on negative addends; use %sym>endlabel (2026-05-30)

ATTEMPTED: folded the disp32 field into r9 (effective addend) in elf64-to-m1.M1
(read movsxd [text_buf+rcx], add to r9). RESULT: link error "Target label
_ZL1x_plus_fffffffffffffffc is not valid" → emit_label_ref creates synth labels
named <sym>_plus_<offset_hex>, only DEFINED for POSITIVE addends. Our effective
addend is NEGATIVE (-4 for movl store) → undefined synth → link fails. REVERTED
(restored /tmp/elf64-to-m1.bak + git checkout). Pipeline working again (v4→0,
hello ok).

So the synth/offset mechanism can't express the negative PC-rel adjustment. Use
hex2's custom-base ref instead: `%sym>L` → disp = sym - L (hex2_linker.c
storePointer line 351). Emit a label L at the INSTRUCTION END so hex2 computes
sym - instr_end = correct rip-relative disp for any trailing-imm size.

IMPLEMENTATION (elf64-to-m1.M1, cross-section PC32 branch RELOC_pc32_label ~1535):
when effective addend A = (r_addend + signed disp32 field) != -4:
  1. emit "%sym>L<id>" (label-ref with '>' custom base). Need emit helper that
     writes `%<name>>L<id>`; study FUNCTION_emit_label_ref to mirror name output.
  2. instr_end_offset = r_offset - A  (A negative → r_offset + |A|; for movl
     store A=-8 → r_offset+8 = after disp32+imm32).
  3. record ONE pending label: (id, instr_end_offset). At most one active at a
     time (trailing bytes are within the same instruction; next reloc is in a
     later instruction), so a single global slot suffices — no list needed.
  4. in the EMIT byte loop, before processing each output offset rcx, if
     rcx == pending_offset, emit ":L<id>\n" and clear the slot. Then the normal
     byte/reloc handling proceeds.
  5. when A == -4 (no trailing imm), keep the existing plain `%sym` path.
Need: a label-id counter global, pending_offset/pending_id globals, an itoa for
the id, and emit of ':' / '%' / '>' literals. The field read is movsxd
[text_buf(=[rbp-0x60]) + rcx]; r_offset is rcx; r_addend [rdx+16].
ALT (if M1 too hard): add `%sym+N`/`%sym>+N` integer-addend parsing to
hex2_linker.c storePointer + rebuild hex2 (step ~10) — but M1 assembler must also
pass `+N` through; riskier. Prefer the %sym>endlabel M1 approach.
VALIDATE: /tmp/v4.c→8, /tmp/v5.c→"7 8", battery movb/movw/movl/movq/addl/cmpl
$imm,sym(%rip) vs clang; regression: tcc-darwin-cc hello, gcc-4.6 cc1 still work.
Backup of working elf64-to-m1 at /tmp/elf64-to-m1.bak.

## FIX LANDED: elf64-to-m1 PC32 trailing-immediate addend (2026-05-30)

IMPLEMENTED + COMMITTED (tools/elf64-to-m1.M1): cross-section PC32 relocs now
emit `%sym[_plus_<symoff>]>L<id>` with :L<id> at the instruction END when the
disp field is non-zero (trailing immediate present), so hex2 computes
(sym+off) - instr_end. New helper FUNCTION_emit_base_label_ref + DATA_gt_L +
DATA_label_def_L. Verified the hex2 `%sym>L` custom-base mechanism survives
m1-to-hex2 + hex2.
PROVEN: /tmp/v4.c→8, /tmp/v5.c→"7 8", mixed sizes+arrays+64bit (/tmp/batt.c),
arr[2]=77, add/cmp/or-imm, a C++ struct/array program all CORRECT; C hello and
existing links unaffected.  REAL genmodes rebuilt with our (fixed) toolchain now
emits `#define BITS_PER_UNIT (8)` — the gcc-10 generator miscompile is fixed
FROM-SEED (no clang needed for genmodes).

REMAINING: build/gengtype (our toolchain) now passes the lexer (no more abort)
but SIGBUSes (exit 138) deterministically — a SECOND miscompile in gengtype
beyond the lexer one, previously masked by the lexer abort.  The clang-built
gengtype runs fine on the same input, so it's our-toolchain-specific.  genmodes
(same patterns) works, so it's an edge case / different instruction pattern in
gengtype (or a libiberty member it links).  TODO next: narrow the gengtype
SIGBUS (lldb on the x86_64 binary, or bisect objects: relink gengtype with some
objects clang-assembled to find the bad one; or diff a suspect function's bytes
tcc vs clang).  Meanwhile the clang gengtype (/tmp/cg-gengtype) is reinstalled
as a documented impurity to keep the build progressing to cc1.
