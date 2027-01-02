# Timing the Darwin bootstrap

## Measuring the Nixpkgs handoff

Measure the Intel chain through the first wrapped Clang test on a Mac
with Intel execution enabled. The [stage list](../scripts/darwin-seed-stages.txt)
starts at hex0 and separates Mes, TinyCC, the first C environment,
source extraction, compilers, runtimes and installation.

```sh
SYSTEM=x86_64-darwin MODE=build NIX_MAX_JOBS=1 NIX_CORES=4 \
    STAGES_FILE=scripts/darwin-seed-stages.txt scripts/time-nix-e2e.sh
```

On Apple silicon, run the [Arm stages](../scripts/darwin-arm64-stages.txt)
after the Intel stages. The Arm compiler-rt build needs the first Intel
Clang. Running the Arm list alone charges the cost of building that
compiler to the first stage that needs it.

```sh
SYSTEM=aarch64-darwin MODE=build NIX_MAX_JOBS=1 NIX_CORES=4 \
    STAGES_FILE=scripts/darwin-arm64-stages.txt scripts/time-nix-e2e.sh
```

Continue through the [Darwin stdenv](../nix/darwin-stdenv/README.md)
with the same system and a new log directory. The stage 1 entries
repeat here so you can tell whether the first compiler was cached.
Build GNU Hello twice. The first wrapper needs an explicit libiconv
input. The final one should build the ordinary Nixpkgs package.

```sh
SYSTEM=aarch64-darwin MODE=build NIX_MAX_JOBS=1 NIX_CORES=4 \
    STAGES_FILE=scripts/darwin-stdenv-stages.txt scripts/time-nix-e2e.sh
```

The harness fixes the derivation paths before starting the clock.
Temporary Nix roots keep the plan and completed stages available
through garbage collection. Read `cache.tsv` alongside `stages.tsv`.
A stage includes any missing prerequisites. A cached result measures
reuse. To compare two runs, match the recipes in `plan.tsv` and the
`nar_hashes` in `stages.tsv`. The `output_bytes` column measures disk
blocks with `du`. It can change even for identical contents.

For a store audit, set `NIX_KEEP_INPUTS=1`. Keeping a recipe alone can
still let Nix collect a tool used only at build time. For example, GCC
can run after yacc has gone. The timer keeps available inputs at startup
and adds new outputs after each stage, outside its individual timing.
If a stage fails or you interrupt the timer, it keeps the prerequisites
Nix finished building. A retry can reuse those packages. This takes
extra disk space. Remove the directory named by
`input_roots` in `hardware.txt` after the audit. By default the timer
removes its links on exit.

To find the slow packages inside a stage, set `NIX_BUILD_TIMINGS=1`.
The timer follows Nix build events and writes a `*.log.builds.tsv`
file beside each stage log. Jobs can overlap, so use `stages.tsv` for
wall time. A stopped job also has a duration. Check the stage exit
code before interpreting the results. Leave this option off for
benchmark comparisons to avoid timing the extra log processing.

To see which packages occupied the build by themselves, give
[the timing report](../scripts/nix-build-times.py) all the event logs
from **one** successful run.

```sh
scripts/nix-build-times.py "$logdir"/stages/*.log.builds.tsv | sed -n '1,11p'
```

`elapsed_seconds` includes time spent alongside other jobs.
`alone_seconds` counts only intervals when no other job in the logs
was running. For example, in the [Arm run](#arm-from-hex0-to-the-first-nixpkgs-compiler-test)
the Arm Clang build ran for 8,055 s and spent 5,351 s alone.
The total on standard error counts overlapping jobs once and excludes
idle time. These figures tell us where to look for speedups. They
cannot tell us how a different schedule would perform.

Use `MODE=fresh` to time the chain from hex0 again. The harness gives
the same verified seed a new store name. It also renames the fixed
output containing the libc++ headers and stubs, so the SDK reader
runs again. Pinned downloads can stay in the store. Use `MODE=rebuild`
to ask Nix to compare each stage with its existing output.

Each fresh run chooses a new name for hex0. To build both targets
from the same fresh seed, give the Arm run the Intel log directory.

```sh
intel=$(mktemp -d)
SYSTEM=x86_64-darwin MODE=fresh LOGDIR="$intel" \
    STAGES_FILE=scripts/darwin-seed-stages.txt scripts/time-nix-e2e.sh
SYSTEM=aarch64-darwin MODE=build SEED_FROM="$intel" \
    STAGES_FILE=scripts/darwin-arm64-stages.txt scripts/time-nix-e2e.sh
```

`SEED_FROM` reads only the seed name. Nix evaluates the current
recipes and rebuilds any changed or missing prerequisites. Use the
same setting to continue through the stdenv stages or to retry a
failed run. Give each invocation its own log directory.
To use the compiler for a package outside the timing plan, pass the
same [seed tag to the package set](../nix/darwin-stdenv/README.md#reusing-a-timed-compiler).

To inspect a timed handoff, pass the log directory from a run that
includes `seed-stage1-check`. The inspector reads the seed name from
`hardware.txt` and reconstructs every derivation in `plan.tsv`. It stops
at the first mismatch. Run this before Nix collects the build inputs.

```sh
scripts/inspect-darwin-stdenv.py --system "$system" --timing "$logdir" \
    --verify-store bundle --installed
```

Matching the plan identifies the build. The store and installed checks
verify its outputs. Read `stages.tsv` and `workload-quality.txt` separately
to tell which stages finished and how much other work ran alongside them.
After all 11 steps, [build the inputs to Hello's downloader](../nix/darwin-stdenv/README.md#checking-hellos-downloader-after-a-cache-hit)
and use `--verify-store plan` to check the whole run.

### Intel from hex0 to the first Nixpkgs compiler test

On 31 December the first hex0 build started at 02:19:01 EST. The
wrapped compiler test finished at 05:54:25, **3 h 35 min 24 s** later.
The [build events](verification/nix-stage1-2026-12-31.tsv) match
the derivations for the seed and all 83 ordinary builds needed by
`seed-stage1-check` at `920b1f2`. The table excludes 71 fixed downloads.
Nix registered seven of those during the run. The elapsed time includes
gaps between invocations and overlap with other builds. The timer
rejected the run for benchmark comparisons.

| Longest jobs on the path to Clang | Seconds | Share of wall time |
| --- | ---: | ---: |
| GCC 4.6 front ends | 1,102.89 | 9% |
| GCC 10 and its runtime libraries | 3,340.78 | 26% |
| Clang, LLD and LLVM tools | 4,252.93 | 33% |

These three jobs have to run in sequence. Other work can overlap.
For example, we prepared the LLVM source while building GCC 10.
After Bash, we started the independent GNU packages while Coreutils
was still building. Findutils took 532.93 s. The tools were ready
21 min 31 s after Bash. Summing all the individual jobs would count
some intervals more than once and give 4 h 9 min 36 s.

### Arm from hex0 to the first Nixpkgs compiler test

The Arm test finished at 07:54:52 EST, **5 h 35 min 51 s** after the
same Intel hex0 build. In the [event table](verification/nix-stage1-2026-12-31.tsv),
select `both` and `arm` to follow this path. The two targets share 47
builds, including the first Clang. The 43 additional builds for Arm
start with the shell. The table omits the fixed downloads for both
targets. These timings include other work on the Mac.

The two Clang builds accounted for 61% of the elapsed time. The Intel
Clang took 8,055 s with six workers to build the Arm compiler and tools.
It ran under Rosetta. The Arm TableGen programs it produced ran natively.
Once the Arm shell and libraries were ready, the GNU tools could build
alongside LLVM. They finished at 06:25, well before Clang.

### From the first wrappers to GNU Hello

At `920b1f2` each wrapper needed 12 more derivations to build GNU Hello.
The four longest jobs on the critical path ran in the order shown.
On both targets Perl finished before GMP. Other builds shared the Mac.

| Step | Intel | Arm |
| --- | ---: | ---: |
| M4 | 636 s | 299 s |
| GMP with C++ | 1,589 s | 301 s |
| Coreutils | 1,256 s | 439 s |
| GNU Hello and its tests | 304 s | 56 s |
| Elapsed time for all 12 builds | 1 h 7 min 14 s | 18 min 18 s |

On Intel, two jobs had two cores each. GMP had to wait 249 s after
M4 finished while one job built GNU libiconv and the other built Perl.
On Arm we gave two jobs four cores each and started a third job with
three cores for zlib and libiconv. GMP started within a second of M4
finishing. The times reflect differences in architecture, concurrency
and package versions as well as scheduling.

### Preparing to rebuild Clang on Arm

On 31 December, [stage xclang](../nix/darwin-stdenv/README.md)
needed 135 more builds after stage 1 Hello. When we resumed at
21:21:44 EST, 36 results were still in the store. The other 99
builds took **50 min 16 s** together. Of these, 44 repeated work
from before the pause. Their times add up to 2,514 s, some in
parallel. Keep the inputs of unfinished stages with `NIX_KEEP_INPUTS=1`.

Two jobs had five cores each. A separate four-core job built Python
3.14.11 (421 s) and Ninja (119 s) while the first two worked through
the test dependencies of Apple's libiconv. The last four long steps
ran one after another.

| Step | Time |
| --- | ---: |
| Apple libiconv 115.100.1 | 108 s |
| CMake 4.5.1 | 927 s |
| xcbuild | 138 s |
| Preparing the Apple SDK | 208 s |

### Preparing to rebuild Clang on Intel

The Intel run resumed on 31 December with 43 of the 135 builds
available. The other 92 took **3 h 4 min 44 s** through stage xclang.
Of those builds, 36 repeated earlier work. The longest sequence of
dependencies took 2 h 53 min. Three jobs account for most of it.

| Job | Seconds |
| --- | ---: |
| OpenSSL 3.6.5 | 2,274 |
| Python 3.13.18 | 969 |
| CMake 4.1.6 | 4,813 |

CMake alone took 43% of the elapsed time. The six workers building
xcbuild then needed 625 s. Preparing the SDK took another 602 s.
These builds ran under Rosetta alongside the Arm bootstrap.

### Rebuilding the compiler for stage 2

Each temporary compiler has [two targets](#llvm-target-selection-on-30-december-2026).
LLVM and Clang accounted for 7,397 s of work under Rosetta and 2,719 s
on Arm. Clang built after LLVM and the Apple linker. Most of the other
jobs took less than a minute each.

| Build | Intel 21.1.8 | Arm 23.1.7 |
| --- | ---: | ---: |
| LLVM | 3,226 s | 1,410 s |
| ld64 | 189 s | 60 s |
| Clang | 4,171 s | 1,309 s |
| cctools | 131 s | 43 s |
| compiler-rt builtins | 453 s | 126 s |
| compiler-rt with libc | 534 s | 341 s |

These are individual derivation times with other jobs running. The
two pins use different source versions. On Intel, configuring the
builtins took 329 s and compiling them took 68 s. Adding compile
workers can only help with part of that build.

### Building the next SDK and the full compiler

Both stage 3 builds passed the [restricted compiler check](../scripts/check-darwin-closure.sh).
On Intel, building ncurses took 781 s. Configuration needed 376 s,
compilation 142 s, installation 62 s and the final adjustments to the
installed files 199 s. All 327 s of the `xcbuild` job overlapped
with ncurses. On Arm the most expensive job was
[gettext](#configuring-gettext) at 903 s.

Stage 3 then builds the compiler that stage 4 will use. On Arm,
LLVM 23.1.7 needed 6,190 s with four workers. Compilation took 3,474 s
and the upstream tests took 2,584 s. The [full Clang build](STATUS.md#using-the-full-arm-compiler)
added 1,473 s with seven workers. This time includes clangd and
clang-tidy. Other builds shared the machine during both measurements.

The [Intel linker fix](STATUS.md#replacing-a-signed-program-while-it-is-open)
changes LLVM itself. Rebuilding LLVM 21.1.8 with six workers took
11,293 s. The 4,809 build steps took 6,635 s and the check phase
another 4,351 s. Of 68,745 tests, 66,086 passed, 195 failed as
expected, 2,449 were unsupported and 15 were skipped. These counts
matched the previous build. After LLVM, ld64 took 320 s and LLD took
622 s. Both ran alongside the [full Intel Clang build](STATUS.md#using-the-full-intel-compiler).
Clang took 4,993 s with six workers. The 2,256 Ninja steps accounted
for 4,855 s.

### Checking GNU tar twice

The [stage 4 build](../nix/darwin-stdenv/default.nix) checks GNU tar
before installation and again after stripping the executable.
`sparse05` creates a 19.5 GiB test file to check how tar lists a large
sparse file. On this Mac the test skipped itself after creating the
file in both runs. Free space on the store volume fell to 11 GiB during
the second run and returned to 31 GiB when the file was removed.

Exclude just that keyword and pass the build's worker count to Autotest.
On Arm with two workers, all 205 previously passing tests still passed
in both runs, including `sparse03` with its file larger than 8 GiB.
The same 38 other tests skipped. The public GNU tar package keeps the
upstream settings.

| GNU tar 1.35 | Original | Two test workers without `sparse05` |
| --- | ---: | ---: |
| Build tree tests | 359 s | 163 s |
| Installed tests | 337 s | 157 s |
| Whole build | 1,001 s | 686 s |

Both builds shared the machine with other jobs. The signed programs
matched after accounting for their output paths, UUIDs and signatures.
Both created the same ustar archive byte for byte and recovered its
contents.

### Checking the SDK links

The stage xclang SDK has 5,086 links. The Nixpkgs checks call
`dirname` and `readlink` for each link, then `realpath` for a relative
target. A second pass starts a shell and reads each link again to
make absolute links inside the output relative. On Intel the two
passes ran during a 556 s fixup phase.

At `884da26` [one traversal](../nix/darwin-sdk/fix-links.sh) reads
the paths and targets together. Only 77 targets contain a parent
directory. Checking an installed SDK took about 1 s on Arm and 2 s
under Rosetta. The table gives times for the **whole SDK build**.

| Target | Original hooks | Batched checks only | Both operations together |
| --- | ---: | ---: | ---: |
| Intel | 601.90 s | 201.97 s | 99.65 s |
| Arm | 208.06 s | 75.21 s | 87.52 s |

Other jobs ran during these builds. On Arm the two faster versions
finished in the opposite order from Intel. We chose the single pass
because it avoids a shell per link on both machines. Both toolchains
rejected test links with missing targets, cycles or destinations
outside the store. On each architecture the only changed file in the
SDK was the setup hook, which names its own output.

### Generating Ninja's parsers on Intel

Ninja is the only Intel bootstrap package that asks for re2c. The
default re2c 4.5.1 build compiles 67 C++ objects for each of several
language-specific commands. After 22 min 20 s it was compiling its
sixth such command. We stopped that run after 375 object compilations.

At `ec3b9c5` the [stage 1 recipe](../nix/darwin-stdenv/stage1.nix)
builds the general driver alone. It compiled 67 objects for the
driver and five more for the unit tests. All five tests and the
upstream test script passed. The build took **9 min 46 s** including
installation. Both runs had four workers and shared the Mac.

Ninja 1.13.2 then took 293 s to build. Running the new re2c with
Ninja's flags produced different C++ bytes from both files shipped
in the release. The Arm pin uses the shipped files. On both targets
we gave Ninja an input path with spaces and a second input named only
in the dependency file. Changing that second input rebuilt the output.
Repeating either build with unchanged inputs did no work.

### From hex0 to the Nix GCC 10 on 31 December 2026

The [21 stage times](verification/nix-gcc10-2026-12-31.tsv) sum to
1 h 42 min 13 s on the M1 Pro. Each stage started without its output
in the store. We requested one job and eight cores, with substitution
disabled. Other builds shared the machine.

| Intel stages | Seconds |
| --- | ---: |
| 1–3 · hex0 through Mes | 98.86 |
| 4–7 · Mes libc and TinyCC | 883.24 |
| 8–10 · compiler driver and build tools | 257.57 |
| 11–16 · SDK, headers, assembler, linker and nm | 61.26 |
| 17–19 · GCC 4.6 with its runtime libraries | 1,421.52 |
| 20–21 · GCC 10 sources, compiler and runtime libraries | 3,410.98 |

Stages 1–16 ran at `9fb8f3e` and 17–21 at `bc4f80e`. We kept the same
seed tag (`timing-1798701515-87942`) across the two runs. At `920b1f2`
the derivation paths, output paths and NAR hashes still matched for all
21 stages. The sum excludes the time between runs.

In stage 21, Findutils took 4.95 s and GCC 10 took 3,340.78 s. The
compiler alone accounted for about 2,938 s between the first and last
writes to its Make log. Building libgcc took another 31 s and libstdc++
294 s by the same measure.

With GCC 10 in place, Python 3.11.18 and CMake 4.1.6 could build
independently. Nix started CMake at 04:05:49 EST with seven cores and
Python three seconds later with eight. Python finished in 267.22 s and
CMake in 605.98 s. Their combined wall time was about 606 s. Preparing
the LLVM 21.1.8 sources had already taken 20.58 s during the GCC build.

### From GCC 10 to Clang and the Darwin runtimes

At `920b1f2`, GCC 10 built the Intel Clang, LLD and LLVM tools in
4,252.93 s with eight cores. The build log confirmed the
[Makefile count](#llvm-target-selection-on-30-december-2026) of 2,567
objects, including 44 for LLD. That saves 75 compilations. The earlier
run used six cores and the load on the machine changed between runs,
so we cannot attribute the whole time difference to the smaller linker.

Sampling the compiler processes every 12 seconds caught one translation
unit, `llvm/lib/Passes/PassBuilder.cpp`, at 184 s elapsed and a peak
observed resident size of 2.1 GiB. Allow room for several such processes
when setting the number of parallel jobs.

The Intel Clang built both sets of libraries. These are individual
derivation times, including their tests. The Intel jobs requested eight
cores and the Arm jobs six. Other builds shared the machine.

| Built with Clang 21.1.8 | Intel | Arm |
| --- | ---: | ---: |
| Cross-compile the first Arm shell | — | 155.86 s |
| compiler-rt builtins and profiling | 27.60 s | 19.26 s |
| libunwind, libc++abi and libc++ | 93.77 s | 128.40 s |

### Signing the GNU Hello reference

The Nixpkgs GCC wrapper uses a response file when linking. Its linker
wrapper expands the arguments and writes another file for `ld`. During
configure, process samples showed the wrapper running three unsigned
programs by their absolute store paths. [The reference recipe](../nix/scripts/darwin/reference-gcc.nix)
now uses signed copies of `expand-response-params`, `mktemp` and `rm`.

| GNU Hello 2.12.3 with signed output | Workers | Lookups during run | Peak per minute |
| --- | ---: | ---: | ---: |
| Original response file helpers | 3 | 293 | 97 |
| Original helpers, repeat | 2 | 361 | 117 |
| Signed helpers | 3 | 70 | 60 |
| Signed helpers, repeat | 2 | 58 | 30 |

All four runs produced the same signed executable. The guard counts
system-wide `DetachedSignatures` lookups. Concurrent builds can contribute
to the counts, and the rolling minute can include events before startup.

### Rebuilding GCC 16 on Intel

On 31 December the two GCC 16.2.0 builds and the four intervening
library builds took **2 h 45 min 11 s** in total. The Intel jobs used
Rosetta on the M1 Pro, with one job and four workers. These are the
times for successful, uncached stages at `b8f49e8`. They exclude a
pause during the first attempt at GMP. Other builds shared the machine.

| Stage | Seconds |
| --- | ---: |
| GCC 16.2.0 built by GCC 10.5.0 | 4,279.54 |
| GMP 6.3.0 | 870.94 |
| MPFR 4.2.2 | 395.66 |
| MPC 1.4.1 | 130.41 |
| ISL 0.28.1 | 217.19 |
| GCC 16.2.0 built by GCC 16.2.0 | 4,016.83 |

The compilers accounted for 84% of that time. Building
[GNU Hello 2.12.3](STATUS.md#rebuilding-gcc-16-with-itself) without
the compiler runpaths took another 473 s and 419 s respectively with
three workers. These timings cover the Nixpkgs-backed comparison.
The Darwin stdenv experiment goes from GCC 10 to Clang directly.

### Timing just the GCC comparison

The [default stage list](../scripts/nix-bootstrap-stages.txt) follows
the 29 checkpoints needed for `gnu-hello-hash-comparison`. The
[audit](../scripts/collect-nix-stages.py) checks that each belongs to
the comparison's build graph. It also records [six other packages](../scripts/nix-bootstrap-extras.txt)
that use some of the same tools. To measure them separately, run

```sh
SYSTEM=x86_64-darwin MODE=build \
    STAGES_FILE=scripts/nix-bootstrap-extras.txt scripts/time-nix-e2e.sh
```

On 31 December all 35 packages passed `nix store verify` with the
same seed tag. Of the four missing outputs, the standalone GCC 4.6
build took 1,058 s and GNU patch took 1,048 s. The other two took
under a second each. None of the four feeds the comparison. The timer
rejected this run as a benchmark because other Nix builds were active.

### Sharing hex0 with the Darwin build on 1 January 2027

At `5580db6` the first Intel hex0 ran at 10:20:03 EST. The GCC
comparison started at 11:00:25 and finished at 17:09:45, **6 h 49 min
42 s** after hex0. We used one job with three workers under Rosetta.
The M1 Pro was also building the Darwin stdenvs, so the timer rejected
the run for benchmark comparisons.

The [29 checkpoints](verification/nix-gcc-2027-01-01.tsv) include
nine results shared with the Darwin build. Two source trees and the
Nixpkgs GCC reference were already cached. Their times measure reuse.
Nix built the other 17 results during the **6 h 9 min 20 s** comparison.

| Compiler build | Seconds |
| --- | ---: |
| GCC 10.5.0 | 9,398.67 |
| GCC 16.2.0 built by GCC 10 | 4,940.67 |
| GCC 16.2.0 built by itself | 4,268.95 |

These three stages accounted for 84% of the comparison. Each needs
the previous compiler. The two builds of Hello took 449 s and 447 s
and produced the same five files. Their signed executables matched the
[earlier hash](STATUS.md#rebuilding-gcc-16-with-itself). All 29 results
passed `nix store verify`. The guard recorded 903 system-wide lookups
with a peak of 40 in a minute during the comparison.

### Compiler and runtime checks on 30 December 2026

We measured the steps separately on an M1 Pro while other builds ran.
At `350cf31`, the Nix build of `seed-gcc10` took 2 h 41 min 53 s. It
included eight missing derivations, among them the SDK, the GCC 4.6
front ends and the GCC 10 source. The system-wide guard observed a
peak of four detached-signature lookups in a minute.

With the filtered SDK, we timed the individual compiler builds using
six cores per job. GCC 4.6.4 took 410.40 s and GCC 10.5.0 with
libstdc++ took 5,895.17 s. Those times exclude the SDK and source
preparation. The GCC 10 build then supplied both Python 3.11.18
(526.88 s) and CMake 4.1.6 (1,627.05 s). These two builds overlapped.

The first complete Nix build of Clang, LLD and the LLVM tools took
6,673.53 s with six cores. This measures the LLVM derivation, including
configuration, installation and the compiler test. The command took
7,693.93 s because it also waited for CMake. It built all 2,642 objects
in the original [linker configuration](#llvm-target-selection-on-30-december-2026).
Verifying the 100 store outputs through LLVM took another 18.73 s.

That Clang built the runtimes for both targets. Each Nix job used
three cores. The C++ times include the shared library exception test.

| From the Nix-built Clang | Intel | Arm |
| --- | ---: | ---: |
| compiler-rt builtins and profiling | 50.15 s | 54.79 s |
| libunwind, libc++abi and libc++ | 230.62 s | 102.42 s |

At `3c74ea8`, the Intel handoff took 4,533.05 s for 35 missing
derivations with one job and three cores. This included compiler-rt.
The command started while Nix was finishing Clang. Another job
built the C++ runtimes. Coreutils (996.52 s), Findutils (557.62 s) and Diffutils
(383.54 s) accounted for 43% of the elapsed time. Installing the
bundle took 23.89 s and running the stage 1 compiler test took
14.99 s. Verifying the 139 store outputs through the two bootstrap
files took a further 24.71 s.

For an early test of the handoff we supplied Clang, LLD, Python and
CMake from a separate build. Nix ran two jobs with three cores each.
The runtime builds overlapped. The wall time from the start of the
command to the first Intel wrapper test finishing was 662.91 s.

| Step | Intel | Arm |
| --- | ---: | ---: |
| compiler-rt builtins and profiling | 168.95 s | 174.54 s |
| libunwind, libc++abi and libc++ | 411.14 s | 407.75 s |
| Install bootstrap tools | 24.16 s | — |
| Compile, link and run the wrapper test | 16.55 s | — |

The command also built Nixpkgs' wrappers and response-file helper.
The timings exclude the first LLVM build. Use the stage lists above
to measure the entire chain.

The next run measured individual derivations with one Nix job. It
used the same separate compiler build. The runtime check included
two library search orders, and the Arm check also called an atomic
helper. Both wrappers used the GNU tools and the updated LLD.

| Step | Build cores | Intel | Arm |
| --- | ---: | ---: | ---: |
| compiler-rt builtins and profiling | 3 | 69.97 s | 57.68 s |
| cctools codesign_allocate | 1 | 18.22 s | 22.83 s |
| Install bootstrap tools | 2 | 20.32 s | 6.68 s |
| Compile, link and run the wrapper test | 2 | 9.17 s | 2.82 s |
| Assemble the Csu startup objects | 2 | 12.62 s | — |
| GMP with C++ and its test suite | 3 | 1,466.02 s | — |
| Coreutils 9.11 | 3 | 1,374.07 s | — |
| GNU libiconv 1.19 | 3 | 278.91 s | — |
| GNU Hello 2.12.3 and its checks | 3 | 358.91 s | — |

The Intel pilot Clang built LLVM 21.1.8 for Arm in 13,741.01 s with
four cores. This includes TableGen, Clang, LLD and the binary tools.
It predates the smaller linker. For the two Arm wrapper measurements
we relinked LLD, llvm-objcopy and llvm-lipo with the later fixes.

The last four rows used an earlier stage 1 with the updated tools
supplied to the packages. Builds shared the machine. Differences include
changes in contention, so they cannot establish a speedup.

### Where the first GNU Hello build spent its time

The updated Intel pilot already had the compiler, SDK and file tools.
Nix built nine missing derivations in 4,585.06 s with one job and
three cores. Other builds shared the machine. These are elapsed times
for individual derivations.

| Stage | Seconds |
| --- | ---: |
| Perl 5.42.3 for libxcrypt | 1,124.09 |
| libxcrypt 4.5.2 | 249.00 |
| GNU libiconv 1.19 | 311.49 |
| Perl 5.42.3 with libxcrypt | 1,309.34 |
| Coreutils 9.11 | 1,354.48 |
| GNU Hello 2.12.3 | 228.09 |
| Three configuration helpers | 1.08 |

The two Perl builds accounted for 53% of the command. Using the first
interpreter for every build script removes libxcrypt and the second
Perl from stage 1. Those two jobs took 1,558.34 s in the Intel pilot
and 385.10 s in the Arm pilot. [Stage 4](../nix/darwin-stdenv/build-perl.nix)
also builds a single interpreter with its own compiler. The pilot
timings cover stage 1 only.

The Arm pilot used three cores and built several packages in the
same command. The table gives times for individual derivations.
It excludes compiler construction and work on other packages.

| Arm package | Seconds |
| --- | ---: |
| GMP with C++ and its test suite | 282.12 |
| GNU libiconv 1.19 | 83.23 |
| Perl 5.42.3 for libxcrypt | 314.48 |
| libxcrypt 4.5.2 | 74.40 |
| Perl 5.42.3 with libxcrypt | 310.70 |
| Coreutils 9.12 | 329.91 |
| GNU Hello 2.12.3 and its checks | 73.51 |

### Configuring gettext

Gettext 1.0 runs several configure scripts in one build. On the Arm
pilot the scripts reported 2,786 checks. Sharing a single Autoconf
cache within the build raised the number of cached answers from 349
to 1,703. The configure phase took 343 s, down from 613 s. Both runs
shared the machine with other jobs.

We compared the main output of each build. All 31 Mach-O files had
valid signatures and matching imports and exports. The two installations
had the same layout and references after accounting for their own store
paths. Both copies of `msgfmt` produced identical catalogs from the same
translation.

On 1 January we repeated the comparison with the gettext that prepares
the Arm stage 3 SDK. Each build used three cores alongside the Intel
LLVM build. Of 2,793 checks, the number answered from the cache rose
from 349 to 1,703. The cache stays in the build directory.

| Arm gettext 1.0 | Separate configure runs | Shared cache |
| --- | ---: | ---: |
| Configure | 708 s | 419 s |
| Compile | 429 s | 390 s |
| Install | 71 s | 82 s |
| Whole build | 1,217 s | 903 s |

All 31 signatures verified in each build. After accounting for the
output paths, UUIDs and signatures, all 31 Mach-O files matched byte
for byte. Four compressed manual pages also needed decompression to
compare the paths inside. The other files, links and store references
matched after substituting the output paths. Both sets of tools produced
the same plural catalog, recovered the same translations and extracted
the same message from C source.

### Installing OpenSSL in stage 1

On the Arm pilot, OpenSSL 3.5.10 took 1,089.34 s. The build spent
268 s compiling, 328 s testing, 96 s installing and 373 s in fixup.
The last step compressed manuals and rewrote links. There were 6,513
entries in the manual output and 907 in the documentation output.

With [`no-docs` in stage 1](../nix/darwin-stdenv/stage1.nix), the
same three-core build took 646.85 s. Both runs passed 4,486 tests in
349 files. The library exports and imports matched. Of 142 headers,
only `configuration.h` changed. It now defines `OPENSSL_NO_DOCS`.
Concurrent work varied between runs. The later OpenSSL build still
installs its documentation.

The Intel pilot spent 3,076 s running the OpenSSL 3.6.5 tests.
The default `VERBOSE=y` makes the test harness ignore `HARNESS_JOBS`.
Both Intel builds now use the [Arm pin's settings](../nix/darwin-stdenv/openssl-checks.nix).
The harness can run up to `NIX_BUILD_CORES` jobs and prints details
on failure.

On 31 December we ran the same stage 1 Intel derivation twice. Both runs
passed all 4,521 tests in 356 files. Other jobs shared the Mac.

| `HARNESS_JOBS` | Test suite | Whole derivation |
| ---: | ---: | ---: |
| 2 | 1,404 s | 3,772 s |
| 4 | 795 s | 2,274 s |

On 1 January the [final Intel downloader](STATUS.md#verifying-all-11-steps-together)
needed another build of OpenSSL 3.6.5. Of its 3,565 s, compilation
took 1,181 s, tests 917 s, installation 313 s and fixup 1,123 s.
The last phase compressed 904 manual pages and converted 5,652
links to relative paths. We checked that every link resolved.
The downloader took 10,158 s with at least one job running. The
download itself took 8 s. This work can be measured separately
because the first Hello has already fetched the same archive.

### LLVM target selection on 30 December 2026

The [first linker](../nix/native/macho-only.patch) handles Mach-O on
both processors. Removing the ELF, COFF, MinGW and WebAssembly drivers
also drops the Windows manifest reader. The generated Makefiles for
each host now require 2,567 objects instead of 2,642. We counted the
object rules reachable from the programs in `darwin-seed`. The original
count matched the objects compiled during the Arm pilot.

The smaller LLD saved 5,593,440 bytes on Intel and 5,019,728 bytes on
Arm. We linked each version against the same libraries for its host.
For both target architectures, the two linkers produced identical
signed executables from a static archive and identical shared libraries
and clients. This change affects only the seed tools.

The [temporary compiler](../nix/darwin-stdenv/llvm.nix) needs only
X86 and AArch64. To measure how much work those targets require,
we configured each LLVM release twice with the Intel Clang 21 and
asked Ninja for the commands to build the shared LLVM library.
The two configurations differed only in `LLVM_TARGETS_TO_BUILD`.

| LLVM release | All targets | X86 and AArch64 | Commands saved |
| --- | ---: | ---: | ---: |
| 21.1.8 | 3,340 | 2,195 | 1,145 |
| 23.1.7 | 3,540 | 2,326 | 1,214 |

These are command counts from `ninja -n LLVM`. The effect on build
time depends on the cost of each command. In both Nixpkgs plans the
final compiler retains its default targets and test suite.

A Make command with separate targets for Clang, LLD and each tool
walked the same dependencies repeatedly. [One CMake target](../nix/native/llvm.sh)
lets Make share that work. On the same completed Arm build tree with
two jobs, asking for all 16 programs and the resource headers took
232.97 s with separate targets and 82.06 s with one target. The programs
matched byte for byte. This measures a rebuild with no source changes.
Other builds were running on the M1 Pro during both measurements.

### Perl installation on 30 December 2026

The strip hook launched a program for each file in Perl's library
tree. We timed that hook twice on copies of the same installation on
an M1 Pro. Excluding `.pm`, `.pl`, `.pod` and `.h` files reduced the
launch count from 1,895 to 98 and the time from 66.76 s to 3.62 s.
All 1,897 files matched byte for byte. A separate build with a
comparison compiler passed the install checks with all 53 extensions.
These timings cover the strip hook alone.

## Signed builds on 29 December 2026

Each run started with an empty target and a [source archive](../scripts/package-source.py)
of the revision shown. The upstream downloads were already verified. The
host was a 10-core Apple M1 Pro with 32 GiB of RAM running macOS 27.3.1.
Rosetta ran the Intel programs. MesCC, GCC 4.6 and GCC 10 each had four
workers. Other Nix builds ran on the same Mac.

| Revision | Steps | Wall time | MesCC builds TinyCC (23) | GCC 4.6 (48) | GCC 10 (55) | Peak lookups/min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `4cb1802` | 56 | 51m 49s | 204 s | 602 s | 1,713 s | 160 |
| `3a5cca8` | 55 | 51m 39s | 205 s | 711 s | 1,590 s | 209 |
| `721d791` | 57 | 55m 09s | 197 s | 902 s | 1,587 s | 167 |

At `721d791` the two GCC steps took 41m 29s, **75% of the run**.
Start there when profiling. Step 48 also varies the most. Both the
sources and the competing workloads changed between these runs, so the
times cannot isolate the effect of any one change.

The [records](verification/shell-2026-12-29.json) include source archive
hashes, CPU times and counts of `DetachedSignatures` lookups. The
[guard](../scripts/guard-build.py) observes system-wide log messages.
Available Mach vouchers cannot be inferred from those counts.

## Signed builds on 31 December 2026

The [five runs](verification/shell-2026-12-31.json) used the same M1 Pro
as on 29 December. Each started with an empty target. The last column
counts system-wide detached-signature lookups. Other builds were running,
so these measurements locate expensive steps but cannot establish a speedup.

| Revision | Steps | Wall time | TinyCC (23) | GCC 4.6 (48) | GCC 10 and runtime (55 onward) | Peak lookups/min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `344fc25` | 57 | 59m 16s | 353 s | 748 s | 1,765 s | 41 |
| `7ce987e` | 57 | 59m 33s | 359 s | 671 s | 1,757 s | 28 |
| `da0b97d` | 59 | 72m 22s | 667 s | 981 s | 1,671 s | 32 |
| `ea3a5a1` | 59 | 64m 07s | 364 s | 751 s | 2,025 s | 32 |
| `74df275` | 59 | 50m 31s | 186 s | 530 s | 1,720 s | 29 |

The first two runs used two workers throughout and Apple's tools for
the last step. The last three blocked developer tools and built the same
`libgcc.a` byte for byte. All five passed the separate goal test.

For MesCC and GCC 4.6, the third run used one worker each, the fourth
used two and the fifth used four and three respectively. GCC 10 used
two workers in each case. In the last run, building the C compiler took
1,392 s, the Darwin tools 2 s and the arithmetic library 326 s. Together
these steps took 57% of the build.

## Checking for developer tool dependencies

Run this from a source checkout on macOS with `sandbox-exec` available.

```sh
BOOT_DENY_XCODE=1 BOOT_JOBS=2 scripts/time-shell-e2e.sh
```

To try the worker counts from the 50-minute run, also set
`BOOT_MESCC_JOBS=4` and `BOOT_GCC46_JOBS=3`.

The [profile](../scripts/no-xcode.sb) blocks the standard developer
directories, SDKs and the command-line shims for tools such as `clang`,
`as`, `ld` and `ar`. Source archives can come from a local Nix mirror,
but programs in the store cannot run inside the build. The same profile
applies to the final GCC test.

Fetching sources, timing the build and monitoring the system log stay
outside the profile. The log monitor needs access to `/usr/bin/log` and
the workload monitor needs `ps`. The run records the profile hash in
`harness-files.tsv` and the setting in `environment.txt`. This experiment
checks those specific paths. The build still uses macOS utilities.

The [two runs on 1 January](verification/shell-2027-01-01.json)
used two workers throughout. Each started from an empty directory.
Both passed all 59 steps and took another 9 s for the goal test.
Nix builds ran alongside them, so the timer excluded both samples
from speed comparisons.

| Revision | Wall time | TinyCC (23) | GCC 4.6 (48) | GCC 10 (55) | libgcc (57) | Peak lookups/min |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `158512e` | 55m 57s | 351 s | 631 s | 1,347 s | 286 s | 28 |
| `5580db6` | 56m 37s | 346 s | 649 s | 1,364 s | 303 s | 29 |

The two GCC compiler builds accounted for 59% of each run. Building
the GCC 10 arithmetic library took another 9%.

To repeat the [tool comparison](STATUS.md#building-gcc-with-apples-developer-tools-blocked),
hash the same rows in each run's manifest. They include modes, file
hashes and link targets. This works even after removing the build tree.

```sh
awk -F '\t' '$6 ~ /^\.\/(bin|darwin-tools\/bin)\//' \
    "$LOGDIR/attempt-01/target-manifest.tsv" | shasum -a 256
```

## Repeating the measurement

On an otherwise idle Mac, run this from the repository root.

```sh
BOOT_JOBS=4 scripts/time-shell-e2e.sh
```

The [harness](../scripts/time-shell-e2e.sh) verifies downloads before
timing, builds a fresh target with signing enabled and times the GCC
goal test separately. It records per-step timings, host load and the
source manifest. The guard covers the build and the goal test. Leave
signing on. Use `RUNS=5` for a series on one revision. Set
`MAX_ATTEMPTS` above `RUNS` to allow for rejected samples.

For small experiments, [bench-executable.py](../scripts/bench-executable.py)
requires at least five alternating baseline/candidate pairs, successful
exits and identical output. Compare the generated files too. Reusing
GCC objects across stages requires matching compilers, flags, generated
headers and dependencies.

## 2026-10-07 component benchmarks

The MacBookPro18,3 had 32 GiB of RAM and ran x86-64 tools under Rosetta 2.
OS information and all five raw pairs are retained in
[`benchmarks/2026-10-07/`](benchmarks/2026-10-07/). The Make/TinyCC experiments
finished before the signed bootstrap began. The catm experiment overlapped
an early signed bootstrap. `pmset -g therm` reported no thermal/performance warning.

| Workload | Baseline median wall | Candidate median wall | Baseline / candidate |
|---|---:|---:|---:|
| 20 Make `--version` launches, unsigned vs signed | 0.1923 s | 0.1815 s | 1.059x |
| 20 TinyCC `-v` launches, unsigned vs signed | 0.2063 s | 0.1962 s | 1.051x |
| Build catm, smoke-test and hash output, bytewise vs sparse padding | 19.8746 s | 1.4230 s | 13.966x |

These small launch differences did not predict the result for a complete
build. Signing was optional for this experiment. It is now the default.

Sparse catm padding removes millions of one-byte read/write calls. Median
system CPU fell from 16.3819 s to 0.0362 s, with identical executable SHA-256
across all ten builds. This saved about 18 seconds in one stage. The
wrapper ran the concatenation test and hashed the resulting program.
The JSON `executables` fields identify the wrappers themselves.

The single-segment macho-patcher and ELF converter now end at their declared
16 MiB LINKEDIT boundary. Rebuilding both confirmed that trimming the
trailing zeros preserved all bytes within the declared segments. Both passed strict ad hoc signing and the converter produced the
same symbols as before.

## Completed clean pair (2026-10-07/08)

Both variants built from seed using the same isolated source revision
`4cefc2cbb75b5c94cb291f9ce8a7c3557382f252`, with fresh per-variant targets and
caches. Both include sparse catm padding and the corrected Mach-O extents.

| Variant | Full build wall time | User CPU | System CPU | Goal checks |
|---|---:|---:|---:|---:|
| Unsigned | 29,450.30 s (8h10m50s) | 14,035.26 s | 14,952.98 s | 9.97 s, passed |
| Signed | 29,733.03 s (8h15m33s) | 14,097.47 s | 15,432.32 s | 9.72 s, passed |

Signed execution took **282.73 s longer (+0.96%)** in this pair.
A single pair cannot distinguish this small difference from variation
in run order and host load.

Both builds produced 134-member core runtime archives, passed recursion and
signed/unsigned 128-bit division tests with bootstrap-archive link-map checks,
and left their tracked source tree unchanged. The signed TinyCC, GCC 10 `cc1`
and `xgcc` also passed strict signature verification after the build.

The unsigned build passed before a restricted PATH hid `git-lfs` from
the source audit. The audit passed when repeated with the maintainer
PATH. The signed run started later from the same revision. Build times
include signing and exclude download verification and the gap between
runs. See the [per-stage times, test logs and exit statuses](benchmarks/2026-10-07/e2e/).
