# Darwin bootstrap verification

Start with the [shell timings](PERFORMANCE.md#signed-builds-on-31-december-2026)
or follow the [Darwin build order](../nix/darwin-stdenv/README.md).
The [archive](HISTORY.md) covers runs through November.

## 1 January 2027

### GNU Hello with both final compilers

Both targets passed all 11 [Darwin steps](../scripts/darwin-stdenv-stages.txt)
on an M1 Pro. We started with the same Intel hex0, used Rosetta for
Intel executables and reused completed steps between runs. Nixpkgs
used the [unpacker and tools](../nix/native/bootstrap-files.nix)
from the seed. Neither remains in the final stdenv.

| Target | Revision | Final Clang | Store paths in stdenv | Signed programs and libraries |
| --- | --- | --- | ---: | ---: |
| Intel | `e075225` | 21.1.8 | 72 | 377 |
| Arm | `b8fcd92` | 23.1.7 | 74 | 386 |

Each stdenv built a [C++ program](../scripts/check-darwin-closure.sh)
with host executables blocked. It linked a C bitcode archive, caught
an exception and printed 42. Each [Objective-C++ test](../nix/darwin-stdenv/check.nix)
loaded Foundation and recorded one call to `main`.

The final compilers built the unmodified GNU Hello 2.12.3 recipe.
Both programs printed `Hello, world!` with an empty search path. Each
loaded just two libraries from the store, `libiconv.2.dylib` and
`libcharset.1.dylib`. To repeat these checks, follow the
[handoff instructions](../nix/darwin-stdenv/README.md#verifying-every-timed-step).

We repeated both builds with [Apple's shells blocked](../nix/darwin-stdenv/README.md#can-nix-build-hello-without-the-host-shell).
Removing `/bin/sh` from the recipe alone left it readable. With the
global sandbox paths restricted too, both builds passed. Each complete
installation matched its original Nix archive hash. We also replayed
the Intel builder outside Nix with the eight scripts that name a host
interpreter blocked. All three installed files matched. We exercised
the [two skipped cases](#does-hello-need-a-host-shell) separately.
Hello printed the 444-byte greeting and reported a write error on
a read-only output descriptor.

### What else can the linker read?

The [installed check](../scripts/inspect-darwin-stdenv.py) read the
static libraries in both compiler environments. Each member after
the optional symbol index was a Mach-O object for the target. The
Intel environments also supplied eight startup objects outside the
archives. The counts include libraries shared between stages.

| Environment | Archives | Objects in archives |
| --- | ---: | ---: |
| Intel stage 2 | 254 | 5,504 |
| Intel final | 309 | 5,038 |
| Arm stage 2 | 269 | 6,033 |
| Arm final | 324 | 5,541 |

Looking for universal binaries by their first four bytes also found
`share/gettext/javaversion.class` in both final environments. GNU
gettext 1.0 installs these 510 bytes from its release archive. We
read the two methods. The constructor calls the parent constructor
and `main` prints `java.specification.version`, as in the adjacent
`javaversion.java`. Both configure logs reported no Java virtual
machine. The check records the class under `javaClasses` and requires
the same path suffix, hash and absence of execute permission.

### Using the full Intel compiler

At `e075225` the stage 4 audit checked 386 outputs from 347 local
builds, 241 fixed outputs and six prepared SDKs. The six source
recipes to replay matched the [earlier list](#source-inputs).
The [restricted build](../scripts/check-darwin-closure.sh) linked
and ran a signed C++ program that printed 42.

We compiled the [same C program](#using-the-full-arm-compiler) with
the stage 2 and stage 4 compilers on both systems. All four compilers
produced identical objects and signed executables for each target.
The universal binaries also matched. Their SHA-256 was
`b62f8bb7c4cb6ff1788ce67b129d13551bd139a6ab9c9924ef0777109d740fb4`.

The two seed Clangs produced the same objects as these later compilers.
We used the seed LLD instead of ld64 to link them. Both architectures
and both seed runs produced the same signed universal binary, with SHA-256
`e8e868bb8be2f27a44b6c7cca703c78fb1277e88e19f92fba90057e71462ea46`.
Each slice returned 42 for the argument 7 and 30 for the argument 5.

The Intel build passed the same CMake, libclang and static analysis
checks as Arm. We also gave both versions of `hmaptool` a header
in a directory with spaces in its name. Each compiler rejected the
missing include, then found the header with either a header map or
a virtual framework. The maps matched byte for byte.

### Replacing a signed program while it is open

The first full Intel LLD left Intel programs unsigned. An Arm program
passed `codesign --verify --strict` but failed to start. Copying the
bytes to another file made it run. At `e075225` the Intel rebuild used
the same [signing and output rules](../nix/darwin-stdenv/README.md#keeping-the-linkers-consistent)
as the seed linker.

With stage 2 Clang and the new LLD, we linked six replacements for
`conftest` under Rosetta. Each time we kept the previous file open.
Each descriptor still read the original bytes. Opening the name again
gave a different inode. Both Intel and Arm programs passed signature
verification and returned the new value. LLD also honored both
explicit signing options. We repeated the test with the full Intel
compiler. We only launched signed programs.

We extended the [exception test](../nix/native/runtimes.sh) to compare
the new LLD with ld64. Each linked a C++ library with a C function
from a bitcode archive. On a worker thread, an exception crossed the
library boundary and both destructors ran. We combined the Intel and
Arm slices of each program and library. Both programs could load
either library on both processors.

### Linking with the seed runtimes

We repeated the exception test with both seed Clangs and both seed
linkers. The C bitcode archives and C++ objects matched across the two
compilers and two fresh seed names. Each universal program could load
either universal library. For both slices, dyld reported the matching
seed-built libc++ and libunwind.

To test the [C++ stubs](../nix/darwin-sdk/README.md#when-to-use-the-c-stubs)
separately, we kept the objects and changed only the link inputs.
Both copies of LLD 21 linked against the SDK 26.4 stub. Both rejected
the `arm64e.x1` entry in SDK 27.0 before resolving the exception
symbols. On Arm, the stage 2 and stage 4 copies of ld64 957.1 accepted
that stub and produced identical programs and libraries for each
architecture. LLD 23.1.7 also linked both targets successfully.

### Repeating the first Python build

The [seed interpreter](../nix/native/python.sh) sometimes lacked
`_struct`. Configure generated `Modules/config.c` before the recipe
selected the built-in modules in `Setup.local`. With the timestamps
from the failed build, Make missed a change 731 ms after it wrote the
Makefile. Moving the change one second later made Make notice it.
At `39b9a50` we wrote the list before running configure.

Python also kept the temporary source directory in `VPATH`. Using a
relative path removed it, but Nix still rejected the rebuild. Nix had
rewritten Python's installation prefix after the linker signed the
executable. Only page 723 failed verification. Substituting the prefix
from the build log in memory reproduced its recorded hash.

We tested the recipe from `5580db6` with the earlier GCC 10. With
relative paths for both the sources and the build interpreter, Nix
reproduced the entire three-worker build with five workers. We moved a
copy to a directory containing a space. Both `python` and `python3`
found their standard library there. CMake used each installation to
generate the same 23,232-byte `HTMLLogger.inc` for Clang.

We repeated the test from hex0 at `5580db6`. With six workers and
then three, Nix produced the same Python installation. Moving a copy
again left the generated header unchanged. Compared with the build
using the earlier GCC, only four store paths in Python's configuration
file changed. The complete installation of Clang, LLD and the LLVM
tools matched byte for byte. Its 554,405,280-byte Nix archive had hash
`sha256-Wnq7/T0X9AxOng25RBVZcVIEVkMgq/raDjlkhjvkLrQ=`.

### Which parts of GCC enter the build?

The [shell unpacker](../scripts/unpack-gcc.sh) and the
[seed tar recipe](../nix/macho/gcc-source.nix) skip `libgo` and, for
GCC 4.6, `libjava`. The C and C++ compilers need neither library.
The release archives still contain them. For example, GCC 4.6 ships
8,069 Java class files and 251 JARs. The Go tests in GCC 10 include
Mach-O and ELF files.

We compared the trees with and without these directories. Every
remaining file, link and directory matched, including the execute bits.

| Release | Regular files omitted | Entries retained |
| --- | ---: | ---: |
| GCC 4.6.4 | 24,934 | 51,634 |
| GCC 10.5.0 | 4,407 | 105,238 |
| GCC 16.2.0 | 5,495 | 162,164 |

The two tar implementations produced identical GCC 10 trees, including
GMP, MPFR and MPC. The [seed audit](../scripts/audit-darwin-seed.py)
checks this hash with `--gcc10-source`. Rebuilding GCC 4.6 reproduced
all six installed and intermediate runtime archives.

We repeated the Intel seed with a different store name at `5580db6`.
The GCC 4.6 drivers and front ends matched byte for byte. GCC 10
records its installation path in the drivers and a checksum for
precompiled headers in each front end. After accounting for these
values, store names, UUIDs and signatures, the four programs matched. The
two installations produced identical objects and signed executables
for a C program and the [C++17 thread test](../nix/macho/check-threads.sh).

### Which packages use the new bootstrap?

At `ae6d505` we evaluated [56 packages](verification/darwin-packages-2027-01-01.tsv)
on each target, first with the timed seed and then with the ordinary
seed. The table counts distinct recipes reachable from each package,
including the package itself. These are dependency checks. They do
not require building the packages.

Every plan reached the seed unpacker and tools. None used either
stock bootstrap file. We checked the stock download URLs and hashes
as well as the recipe paths. The 56 plans together reached 1,823
recipes on Intel and 2,247 on Arm. The native build, host and target
package sets all selected the same final stdenv on each system.

At `d0e9bde` we repeated the [package audit](../nix/darwin-stdenv/README.md#which-bootstrap-does-a-package-use)
with the ordinary and timed seed names. All recipe counts matched. On each
target, 32 packages reached the final stdenv. The other 24 included
tools and libraries built along the way, such as Clang and zlib.

```sh
table=docs/verification/darwin-packages-2027-01-01.tsv
log=$(mktemp -d)
for system in x86_64-darwin aarch64-darwin; do
    tail -n +2 "$table" | cut -f1 |
        xargs scripts/inspect-darwin-stdenv.py --system "$system" --package \
        > "$log/$system-packages.json"
done
```

This check caught a missing [source pin](../nix/darwin-stdenv/intel-sources.txt).
Intel Node.js asks for the stage 4 signer even though the Intel
stdenv and GNU Hello can build without it. The seed tools unpacked
sigtool 0.1.3 to the same tree as Nixpkgs. All 11 timed recipes on
both systems stayed the same.

We used that signer on Intel and sigtool 0.2.3 on Arm. Each signed
two programs and their universal binary. The three files matched
byte for byte across signers. We verified each signature and launched
both architectures separately. Every run returned 42.

Reading the universal binary exposed a gap in the [installed
check](../scripts/inspect-darwin-stdenv.py). With `-arch all`, LLVM
21's `llvm-otool` showed only the host architecture. We confirmed
both slices with `llvm-objdump` and by reading their load commands
directly. The audit now rejects a universal file where the seed
requires a single architecture. It also rejects a static archive
with an unreported bitcode member. All 83 archives per seed passed,
with 1,923 Intel objects and 2,034 Arm objects.

Language runtimes and compilers can have their own bootstrap binaries.
For example, the Nix package requests a Rust distribution on both
targets and a Go distribution on Arm.

```sh
jq -r '.packages.nix.additionalFixedOutputs[]' "$log"/*-darwin-packages.json |
    grep -E -- '-(go1|rust-1).*darwin.*tar'
```

### Verifying all 11 steps together

Following just the last Hello would have missed the three compiler
tests and the first Hello. The [whole-plan check](../nix/darwin-stdenv/README.md#verifying-every-timed-step)
ran all five programs with the expected libraries on each target.
For Intel this covered six more store outputs than following Hello alone.

| Target | Local builds | Local outputs | Fixed outputs | Additional builds for the downloader |
| --- | ---: | ---: | ---: | ---: |
| Intel | 409 | 470 | 258 | 16 |
| Arm | 415 | 472 | 263 | 15 |

Stage 1 had already fetched the Hello archive. The totals include
the extra builds needed to repeat that download with the final curl,
8.23.0 on Intel and 8.24.0 on Arm. Both downloads from the GNU mirror
matched all 1,189,208 bytes. Nix kept the earlier producer in the
store database. The other six Intel and 23 Arm source recipes in
the reports matched the [earlier replay](#source-inputs).

On Arm we rebuilt 11 outputs used by the downloader. Nine reproduced
their original archive hashes. The two Nixpkgs Perl 5.42.3 builds
differed. Neither enters the installed compiler environment.

For each Perl we kept the result of a separate `nix build --rebuild`.
Only `perl`, `perl5.42.3` and `libperl.dylib` differed, in their
UUIDs and signatures. The installed files passed signature checks.
For the comparison copies, restoring the temporary installation path
in memory made every page match its signed hash. This explains the
failed comparison. We no longer had the first installations to
explain the earlier change in archive hashes.

### Linking a package from another flake

We extended the [timed package set](../nix/darwin-stdenv/README.md#reusing-a-timed-compiler)
with a C program. It checked the zlib header and library versions,
then compressed and recovered `Hello, Darwin!`. We linked the same
object three ways, using the archive, the shared library and the flags
from `pkg-config --libs zlib`.

On Intel, zlib 1.3.2 lists the archive directory first. On Arm, zlib
1.4 lists only the shared library directory. The default Intel program
matched the static build byte for byte. The Arm program matched the
shared build. We used the same filename for all three copies because
the signature includes it. All six signatures passed verification.
With an empty search path, dyld loaded the corresponding store library
only for the dynamically linked copies.

### Repeating the final Arm build in a different directory

At `2d112f4` Nix rejected a one-worker rebuild of GNU Hello. Its
74,208-byte executable differed in the 16-byte UUID and the signature's
32-byte hash of the first page. A longer build directory moved the
signature by changing the size of the debug map. Stripping the map
left the UUID behind.

With the [ld64 fix](../nix/darwin-stdenv/ld64-debug-map.patch) at
`b8fcd92`, we built an executable, a library and a plug-in in three
directories of different lengths. Each file had three different
signature offsets. The stripped copies matched and every signature verified.
`dsymutil` still found the objects, and `llvm-dwarfdump` verified the
matching debug symbols. Changing a function from adding 6 to adding 7
changed all three UUIDs.

All 11 steps passed again. We [exported the source](../scripts/package-source.py),
unpacked it without Git and compared the recipes and output paths for
23 Arm steps and 44 Intel steps. Both lists matched the checkout.
With one worker, Nix reproduced the Arm compiler test and Hello from
the four-worker run. The [restricted build](#does-hello-need-a-host-shell)
also matched all three installed files byte for byte. Both copies of
`bin/hello` had SHA-256
`e69865c5cc0c5145fac362699a9613a272c786d25be6bcfe558a7b930213d262`.

The [compiler check](../scripts/inspect-darwin-stdenv.py) verified 448
outputs from 394 local builds and 248 fixed outputs. It inspected six
prepared SDKs in the build graph. The 23 requested recipes for cached
sources matched the [earlier replay](#source-inputs). The final
environment had the same number of paths and signed files as below.

### Building GNU Hello with the final Arm stdenv

At `2d112f4` all 11 [handoff steps](../scripts/darwin-stdenv-stages.txt)
passed on Apple silicon. Nixpkgs took both bootstrap files from the
Intel hex0 chain. Its final stdenv had 74 store paths. None led back
to the bootstrap tools. All 386 Mach-O programs and libraries had
valid signatures. Reading their load commands directly confirmed
the 44 store libraries, nine system imports and two search paths
reported by the rebuilt `llvm-otool`.

The [restricted compiler check](../scripts/check-darwin-closure.sh)
linked a C bitcode archive with a C++ program that caught an exception
and printed 42. The [Objective-C++ client](../nix/darwin-stdenv/check.nix)
loaded Foundation and recorded one call to `main`. A separate flake
used the [same package set](../nix/darwin-stdenv/README.md#reusing-a-timed-compiler)
to build a signed C++17 program with no store references.

The ordinary GNU Hello 2.12.3 recipe passed its build and installation
checks. With an empty search path it printed `Hello, world!`. Its only
other store path supplied Darwin's `libiconv.2.dylib` and
`libcharset.1.dylib`. The [change to the tar tests](PERFORMANCE.md#checking-gnu-tar-twice)
changed the stdenv path. Both the compiler test and Hello kept the same
Nix archive hashes.

#### Does Hello need a host shell?

Of the installed scripts, 22 in gettext, xz and bzip2 named `/bin/sh`.
Gettext's `spit` asked `/usr/bin/env` for Python. We replayed Hello's
builder in a temporary directory outside Nix. We denied reads of all
23 scripts, `/bin` and `/usr/bin`, and checked the denials before unpacking.
Only programs from the stdenv or the working directory could run.
The other readable store inputs were the tarball, the version check
hook and two Nixpkgs builder scripts.

Five tests passed in each build. We exercised the [two skipped cases](#building-gnu-hello-with-both-seed-compilers)
separately. Both programs printed the 444-byte greeting and failed
with a write error on a read-only output descriptor. The two signed
executables differed only in the UUID and the hash of the first page
that contains it. This checks which tools Hello needs. Other packages
can still use the host shell permitted by Nixpkgs.

### Building GCC with Apple's developer tools blocked

With the Command Line Tools installed, we checked read and execute
permissions under the [restricted profile](../scripts/no-xcode.sb).
All 78 names for the developer tool launcher, including `c++filt`,
failed both checks. So did `xcrun`, `xcode-select` and the installed
Clang and `llvm-cxxfilt` files.

At `158512e` all 59 steps passed in [55m 57s](PERFORMANCE.md#checking-for-developer-tool-dependencies).
Both GCC 10 programs returned 7. The guard and a separate count from the
system log agreed on 55 detached-signature lookups, with a peak of 28
in one minute.

Compared with `74df275`, the two tool directories matched byte for byte.
They contained 40 signed programs, the unsigned hex0 seed and three
links. The GCC 4.6 drivers and front ends, GCC 10 driver and C front end
and all 120 members of `libgcc.a` also matched. Some intermediate files
differed. For example, the four copies of GCC's `fixincl` helper in
the work tree contained the temporary directory name.

At `5580db6` we left the Go and Java libraries in the release archives.
The new manifest had 31,725 fewer entries, all under those libraries.
The same 59 steps passed in 56m 37s. The two tool directories, both
sets of GCC drivers and front ends, and the arithmetic library still
matched. The guard and the system log agreed on 92 lookups during the
run. The peak of 29 included one lookup just before the build began.

### Running the shell compiler from five files

The [two test programs](../scripts/gcc10-goal-test.sh) need no headers.
GCC's driver calls the C front end, assembler and linker. The linker
also needs the archive containing the 128-bit division routines. After
a [shell build](../README.md#build-and-run-a-c-program), copy those
five files into a new directory.

```sh
gcc=${TARGET:-"$PWD/target"}/work/gcc10-all-gcc/build/gcc
tools=${TARGET:-"$PWD/target"}/darwin-tools/bin
log=$(mktemp -d)
kit="$log/Compiler tools"
mkdir -p "$kit/gcc" "$kit/darwin-tools/bin"
cp "$gcc/xgcc" "$gcc/cc1" "$gcc/libgcc.a" "$kit/gcc/"
cp "$tools/as" "$tools/ld" "$kit/darwin-tools/bin/"
TARGET="$kit" GCC10_BUILD="$kit" scripts/guard-build.py --report "$log/guard.tsv" -- \
    /usr/bin/sandbox-exec -f scripts/no-xcode.sb scripts/gcc10-goal-test.sh
```

At `5580db6` the [five files](verification/shell-2027-01-01.json)
totalled 47,316,626 bytes. We also blocked reads from the original
build directory and the Nix store. Both programs returned 7. Omitting
any one file made the test fail. The programs still load libSystem.

### Linking bitcode on both targets

The first rebuilt Intel LLVM 21.1.8 and Arm LLVM 23.1.7 each optimized
the same function, `6 * n + 6`, and emitted an object for each target.
For a given target the objects matched byte for byte. Linking each to
a caller with the corresponding seed Clang and LLD also produced
identical signed programs. All four returned 42 for input 6.

Both rebuilt Apple linkers linked an ordinary archive and an archive
containing bitcode. The latter loaded the corresponding rebuilt
`libLTO.dylib`. Both programs returned 42 on each target. For an
executable, a library and a plug-in, the default link matched an
explicit `-adhoc_codesign` link. With `-no_adhoc_codesign`, all three
files had no signature. We only ran the signed programs. A relocatable
link with `-r` produced an unsigned object.

At `dd40a50` the [compiler check](../nix/darwin-stdenv/check.nix)
passed in stages 1 and 2 on both targets. In a second build we
checked the header of each input before archiving it.
The C object held LLVM bitcode and the Objective-C object held native
code. Each repeat produced the same executable as the first build.

### Finding LLVM's test inputs

LLVM 23 uses `__FILE__` to find the library resolver's YAML files.
With the temporary build prefix removed, the path depends on where
the test runs. In a separate Arm build of `LibraryResolverIT`, all 13
tests passed from the directory containing `source/`. From the LLVM
build directory, the same executable skipped all 13 and returned success.

At `8856f31` the [resolver tests](../nix/darwin-stdenv/orc-test-inputs.patch)
use the source directory that LLVM records beside the test executable.
All 13 passed from both directories and from an unrelated directory.
Pointing the test at an empty directory made setup fail.

### Using the full Arm compiler

At `9790dfa` the stage 4 store check covered 394 outputs from 358 local
builds and 245 fixed outputs. It checked six prepared SDKs. The 23
sources with a different recorded builder matched the
[earlier replay list](#source-inputs), including the requested recipes.

LLVM 23.1.7 reported 77,319 tests. Of these, 74,126 passed, 187 failed
as expected, 2,970 were unsupported and 36 were skipped. The
[installed llvm-config](../nix/darwin-stdenv/llvm-config-installed.patch)
listed 20 targets. All 60 static archives it requested for `core native`
were present. A C++ client linked to LLVM Core both ways, once with
the archives and once with the shared library. Both copies printed the
same IR. A separate CMake project found LLVM and Clang. Its C client
used libclang to evaluate enum constants from two inputs, giving 42 and 30.

The Arm stage 2 and stage 4 compilers each compiled the same C program
for Intel and Arm. The objects, signed executables and universal binary
matched byte for byte across stages. Splitting the universal binary
restored both executables. Each returned 42 for input 7 and 30 for input 5.

Moving the [Python helpers](../nix/darwin-stdenv/README.md#run-one-step-at-a-time)
let `intercept-build` start, but Make still could not find `intercept-cc`.
With the [wrapper lookup](../nix/darwin-stdenv/scan-build-wrappers.patch)
fixed, a build with an empty search path recorded both C and C++ commands.
`scan-build-py` and `analyze-build` each generated a report for a division
by zero and none after correction. Clang's compiler and library outputs
had no runtime dependency on Python.

### Repeating the Arm compiler runtimes

Two builds of compiler-rt produced different archives even though
they linked the [same test](../nix/native/check-builtins.c) to
identical executables. We found three sources of variation.

* **Archive index.** Nixpkgs sets `ZERO_AR_DATE`. Apple's ranlib still
  put the build user's ID, group and file mode in the index. With the
  [cctools patch](../nix/darwin-stdenv/ranlib-deterministic.patch),
  rebuilding the index with umasks 022 and 077 produced the same bytes
  as `ranlib -D`.
* **Source names.** Overflow checks and sanitizer reports use
  `__FILE__`. The [compiler flags](../nix/darwin-stdenv/llvm.nix) keep
  names like `source/compiler-rt/lib/builtins/absvdi2.c` and remove the
  temporary prefix. The two runtime builds had 569 such occurrences.
* **Object names.** ld64 computes each library's UUID before strip
  removes its debug map. Relinking the same sanitizer objects in three
  directories of different lengths changed the UUIDs. With
  `-oso_prefix .`, all eight signed libraries matched byte for byte
  across those directories.

At `3e2d203` two Nix build users produced identical builtins archives.
At `5853cb8` we built compiler-rt with libc under two users and
different output paths. All 15 archives matched. The eight
shared libraries had matching UUIDs and identical bytes after accounting
for their own install names and signatures. Both sets of signatures
verified. The development output points to its corresponding libraries.

The separate output paths matter here. In a `nix build --rebuild`
comparison, Nix installed the libraries under a temporary store name and
rewrote that name after signing. The first page of each comparison copy
then failed signature verification. Substituting the original temporary
name in memory reproduced the recorded page hash in all eight cases.

### Inspecting both stage 2 compilers

The [installed check](../nix/darwin-stdenv/README.md) at `0bfb6e6`
followed the inputs through `seed-stage2-check`. The last two columns
cover only the installed stdenv. Both still include bootstrap tools.

| Target | Local builds | Local outputs | Fixed outputs | Store paths | Signed images |
| --- | ---: | ---: | ---: | ---: | ---: |
| Intel | 259 | 288 | 238 | 85 | 341 |
| Arm | 268 | 292 | 242 | 87 | 350 |

On both targets the Objective-C++ program printed 42. The corresponding
`llvm-profdata` counted one call to `main`. The program loaded no libraries
from the store.

We also read the Mach-O load commands directly. This gave the same
imports and two search paths as `llvm-otool -lv` on each target.
Counting weak imports and reexports, the Intel tools named 41 store
libraries and the Arm tools named 42. Each had nine system imports.
The client added Foundation.

Both versions of grep installed `egrep` and `fgrep` with `/bin/sh`.
On Arm the same was true of `config.guess` and `config.sub`. The
temporary Intel Clang included 11 analysis scripts that asked
`/usr/bin/env` for Python or Perl. On both targets `analyze-build`,
`intercept-build` and `scan-build-py` failed to import `libscanbuild`
with the rebuilt Python. Adding Clang's library directory to
`PYTHONPATH` let all six commands display their help.

Both installed environments also passed the
[restricted build](../nix/darwin-stdenv/README.md#can-the-installed-compiler-still-build-a-program).
Their own Bash, Clang, archiver and linker produced signed C++ programs
that printed 42. On Arm, removing either the execution restriction or
the store read restriction made the check fail before compilation.

### Reading the prepared sources

The [source inventory](../nix/darwin-stdenv/README.md#what-binary-data-comes-with-the-sources)
covered 55 fixed outputs on Intel and 58 on Arm. The two targets
shared 23, leaving 90 distinct outputs with 403,320 regular files.
Nix verified each output against its declared hash.

Of the 741 files found by execute bit or `.exe` suffix, 699 were in
test directories. Ten were PNGs in Meson's documentation. The remaining
32 were Windows launcher templates in the Python installer and setuptools
sources. They had no execute bit. On both targets the runtime closures
of stage 1 and stage xclang contained no `.exe` files.

Reading file headers found another 1,340 candidates without an execute
bit. All were in test directories. We counted 712 Mach-O headers, 457
bitcode files, 101 archives and 70 files with universal binary magic.
These counts include deliberately malformed inputs such as LLVM's
eight-byte `macho-invalid-fat-header`. All 52 symbolic links resolved
inside their respective source trees.

With a fresh seed at `5580db6`, Nix prepared both sets of libc++
headers again. It reused the other 54 Intel and 57 Arm results by
hash. We [ran those recipes offline](../nix/darwin-stdenv/README.md#checking-the-source-builders)
with their new tools. All 111 matched. The replay took 11 min 7 s
on Intel and 13 min 31 s on Arm. Preparing LLVM alone took 580 s
and 636 s respectively. The list of 2,081 candidates was unchanged.

### Which linker does Clang describe?

On Arm the seed Clang and LLD built Clang 23.1.7 successfully. The
new driver then failed to compile the Arm builtins for compiler-rt.
Clang records a linker version at configure time and uses it by
default, even with `-c`. The build log showed `Host linker version: 64.`
and the driver rejected `-mlinker-version=64.`.

At `51d9115` the [temporary Clang](../nix/darwin-stdenv/llvm.nix)
asks the newly built Apple linker for its version. The seed linker
still links Clang. The new driver and its Nixpkgs wrapper compiled
with their defaults. We compared the new driver with the earlier
one given the linker's reported version, `-mlinker-version=956.6`.

We compiled a C program for Intel and Arm, linked the two objects
with ld64 and combined the signed programs with `llvm-lipo`. Both
slices returned 42 for input 7 and 30 for input 5. Splitting the
file recovered the original bytes. The objects, executables and
universal binary matched the build with the explicit version.

## 31 December 2026

### Moving the shell compiler

At `74df275` all 59 steps passed in [50m 31s](PERFORMANCE.md#signed-builds-on-31-december-2026)
with developer tools blocked. The guard counted 76 detached-signature
lookups system-wide, with a peak of 29 in one minute. Other builds were
running, so the timer excluded this run from its benchmark.

The signed `xgcc` and `cc1` and the 120 objects in `libgcc.a` matched a
separate build of the last four steps byte for byte. We copied the two
programs, archive, headers and Darwin tools to a directory with spaces
in its name. The driver found `stdio.h` under the new sysroot. Both
[goal programs](../scripts/gcc10-goal-test.sh) returned 7 and the link
map named the copied archive. The [verification record](verification/shell-2026-12-31.json)
includes the source and output hashes.

### Rebuilding the Darwin ports

The first compiler needs the Darwin sources before it can build a
patcher. At `ea3a5a1`, [step 16](../scripts/replay-ports.sh) undid
the [early patches](../nix/patches/stage0) and recovered all 17 files
from the pinned upstream revisions. Each file passed its SHA-256 check.
Applying the patches again reproduced the checked-in sources byte for
byte. The next M2-Planet was built from that result.

At `920b1f2`, [the LLVM recipe](../nix/native/llvm-source.nix) selected
11 projects from LLVM 21.1.8 and applied eight patches with `boot-patch`.
We checked the resulting 22,172 files and three symlinks against the
pinned archive. Applying the same patches to the upstream files with
GNU patch 2.8.1 and zero fuzz reproduced all 11 changed files exactly.
All other files and link targets matched the archive.

For [the Nixpkgs rebuilds](../nix/darwin-stdenv/llvm.nix), we replayed
the patch lists in order on the affected LLVM and compiler-rt files.
All 26 applications succeeded across LLVM 21.1.8 for Intel and 23.1.7
for Arm. The local patches applied with zero fuzz on both releases.
Some patches inherited from Nixpkgs needed GNU patch's default allowance
for changes in surrounding lines. This check covers patching only.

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

With the Mach-O tools, Nix built GCC 10.5.0 and libstdc++ from the
same seed. The [C++17 test](../nix/macho/check-threads.sh) passed a
value between threads and checked the filesystem. At `920b1f2` the
[store audit](../scripts/inspect-darwin-stdenv.py) verified 34 local
outputs and 56 fixed outputs through [stage 21](PERFORMANCE.md#from-hex0-to-the-nix-gcc-10-on-31-december-2026).

### Building Clang from the Intel seed

At `920b1f2`, [GCC 10 built Clang and LLD](PERFORMANCE.md#from-gcc-10-to-clang-and-the-darwin-runtimes)
for Intel. The store audit verified 40 local builds and 60 fixed outputs
through LLVM. With the [runtime libraries](../nix/native/runtimes.sh)
included, the counts reached 42 and 60 for Intel and 50 and 63 for Arm.
The Arm build started its own Bash and used the Intel Clang under Rosetta.

On each target we repeated the exception test with five different links.
All five caught the exception and ran both destructors in order. The
default C++ link and `-lc++ -lm` imported `__Unwind_Resume` from libc++.
Adding `-lm` or `-lpthread` ahead of the driver's default libraries, or
explicitly passing `-lm -lc++`, selected libSystem instead. That is why
the [runtime check](../nix/darwin-stdenv/README.md) inspects the imports.

The new [strip tool](../nix/native/reexport-dylib.patch) preserved
the libcharset re-export and a valid signature in copies of Apple's
libiconv 113 and 115.100.1. For each architecture we built a library,
re-exported it through a second library and changed the install names.
The stripped client linked only against the public library and libSystem,
retained its 32 MiB stack request and returned the expected result.

### Handing the Intel tools to Nixpkgs

At `920b1f2` all [35 Intel stages](../scripts/darwin-seed-stages.txt)
passed, from hex0 to the first wrapped compiler test. The
[build events](PERFORMANCE.md#intel-from-hex0-to-the-first-nixpkgs-compiler-test)
span 3 h 35 min 24 s with other jobs running. Nix verified 84 local
outputs from 83 recipes and 72 fixed outputs, including hex0. Rebuilding
the unpacker, bootstrap tools, stage 1 stdenv and test with three cores
reproduced all four outputs.

The [installed check](../scripts/inspect-darwin-stdenv.py) verified 41
signed images, including the test program, and 1,923 objects in 83
archives. The program found the Objective-C category in the archive,
printed 42 and recorded one call to `main`. At `d8e4e1d`, the loader
check confirmed that the only libraries loaded from the store were
the new libc++ and libunwind. This test still uses the seed Clang.
Nixpkgs rebuilds the compiler in the [later stages](../nix/darwin-stdenv/README.md).

### Handing the Arm tools to Nixpkgs

At `920b1f2` all [14 Arm stages](../scripts/darwin-arm64-stages.txt)
passed. From the same Intel hex0 build, the [run took 5 h 35 min 51 s](PERFORMANCE.md#arm-from-hex0-to-the-first-nixpkgs-compiler-test).
Nix verified 90 local outputs from 89 recipes and 74 fixed outputs.
The unpacker, bootstrap tools, stage 1 stdenv and compiler test all
reproduced with three cores.

The installed check found 41 signed Arm images and 2,034 Arm objects in
83 archives. The wrapper test printed 42, recorded one call to `main`
and loaded only libc++ and libunwind from the store. Both Clangs also
compiled two small C programs for both targets. For each target the
two toolchains produced identical objects, signed executables and a
signed library. After eight replacements of the executable, open file
descriptors still read the old program while new launches ran the new one.

### Rebuilding the Arm runtime libraries

At `cfeeeae`, [`seed-runtime-check`](../nix/native/arm64.nix) compared
the Arm libraries built by the Intel Clang with the ones built by the
Arm Clang. All three archives matched byte for byte, including compiler-rt's
283 builtins and 19 profiling objects. The section contents and symbol
tables of libc++ and libunwind matched too. The two native builds took
49 s and 142 s with two workers.

We also compared the complete dylibs outside Nix. Only the store paths
in the load commands, the UUIDs and the signatures differed. All four
signatures verified. Substituting a different archive or a different
unwinder made the comparison fail.

### Building GNU Hello with both seed compilers

The [stage 1 recipe](../nix/darwin-stdenv/default.nix) adds GNU libiconv
to the inputs of GNU Hello 2.12.3. Both signed executables linked only
to libiconv 1.19 and libSystem. The [timings](PERFORMANCE.md#from-the-first-wrappers-to-gnu-hello)
include the dependencies. The store audit followed each program back
to the Intel seed.

| Target | Local builds | Local outputs | Fixed outputs |
| --- | ---: | ---: | ---: |
| Intel | 94 | 96 | 79 |
| Arm | 100 | 102 | 81 |

On each target five upstream tests passed and two skipped. Darwin has no `/dev/full`,
and `greeting-2` waits for a full moon. We checked both cases separately.
With standard output open for reading only, Hello diagnosed the write
error and exited with status 1. With an empty `PATH`, it printed the
444-byte greeting from `greeting-2` and a second greeting over 20 KiB.

### Preparing the Arm compiler rebuild

At `920b1f2`, [stage xclang](PERFORMANCE.md#preparing-to-rebuild-clang-on-arm)
wrapped the seed compiler with the tools needed to build LLVM.
Nix verified 251 local outputs from 234 recipes and 223 fixed outputs.
Rebuilding the binutils wrapper, compiler wrapper and stdenv offline
with two cores reproduced all three outputs.

We checked the headers of all 12,725 regular files in the prepared
SDK. We found no Mach-O, ELF, archive, LLVM bitcode or Metal library
headers. The SDK still contains binary metadata, including Swift
documentation. All 5,086 symlinks resolved. The 259 links leaving
the SDK stayed within its Nix dependencies. For example, `xcrun`
points to the copy built by xcbuild.

All 27 libraries in Apple's libiconv 115.100.1 passed strict signature
checks. An Arm client linked only to libiconv and libSystem. With two
bytes of output space it converted the first character and reported
`E2BIG`. It resumed at the next character and produced the expected
eight UTF-16LE bytes. The [loader test](../nix/darwin-stdenv/check-reexport.c)
also found `locale_charset` through a stripped copy of libiconv.
On both targets the test rejected an ordinary dependency and accepted
a re-export of the same symbol.

### Using the Nixpkgs wrappers

At `920b1f2` the [wrapper test](../nix/macho/native-stdenv.nix) compiled
a file with spaces in its name through a response file. The wrapped
linker produced a program that returned 42. [GNU Which](../nix/macho/which.nix)
found the wrapped `cc` and itself on a two-directory search path.
Both executables passed signature checks and linked only to libSystem.
Nix verified 52 locally built outputs and 57 fixed outputs for this test
and its prerequisites.

### Rebuilding the GNU Hello reference

At `b8f49e8` the [Nixpkgs reference](../nix/gnu-hello.nix) built GNU
Hello 2.12.3 with GCC 15.3.0. Its old hash matched the unsigned Intel
executable. Asking the linker to sign each program preserved all 12
Mach-O sections. The signed Hello passed Apple's strict signature check,
linked only to libSystem and printed a greeting over 20 KiB long.

The first repeat produced the same executable. Nix rejected the package
because `configure.stdout` recorded a different temporary source path.
After leaving the configure log in the build directory, we built with
three workers and reproduced the entire output with two. Both builds
used the [signed linker helpers](PERFORMANCE.md#signing-the-gnu-hello-reference).
This checks the independent reference for the GCC 16 comparison.

### Keeping the compiler out of GNU Hello

The first GCC 16.2.0 built a signed GNU Hello 2.12.3 that loaded only
libSystem. Even so, `otool -l` showed two `LC_RPATH` entries pointing
into GCC. Linking a single object with two copies of the same compiler
in different directories produced different executables.

With [`-nodefaultrpaths`](../nix/gnu-hello.nix), both links matched
byte for byte. An explicit `-rpath` still worked. All 12 Mach-O sections
of Hello kept their contents and layout. Its Nix closure fell from
3,234,172,520 to 52,480 bytes. Both bootstrap recipes now require
an empty reference list. Nix rejected the original binary under this
rule and named the compiler it would have retained.

### Rebuilding GCC 16 with itself

GCC 10.5.0 built GCC 16.2.0. We used that compiler to build GMP, MPFR,
MPC and ISL separately and then to [rebuild GCC](PERFORMANCE.md#rebuilding-gcc-16-on-intel).
We checked the compiler and library inputs of each derivation. Nix
verified the installed outputs. Both passes compiled and ran the
[mixed C and C++ test](../nix/scripts/gcc-modern/bootstrap-gcc.sh),
including 128-bit division and exception handling.

At `e92fe30` the [comparison](../nix/gnu-hello.nix) passed. Both
compilers produced the same five files. The signed Intel executable
for GNU Hello 2.12.3 had SHA-256
`2f13c772fd298b6a0c387ff704223070d8a6b77fec4c8f7416d015634ccc6f51`.
Each copy ran with an empty PATH and loaded only libSystem. Neither
contained a store path. The Nixpkgs GCC 15.3.0 reference still matched
its own hash. Nix repeated both bootstrap builds with two workers
instead of three and verified all five files each time.

The [local replay](../nix/scripts/impure/build-gnu-hello.sh) initially
produced a different executable. Without the stdenv setup hook, GCC
targeted macOS 10.15. Linking the same objects with the Nixpkgs minimum
of 14.0 switched the linker to chained fixups and reproduced the hash.
The replay now reads that minimum from the pinned platform. A fresh
configure, build and install matched all five files.

The June hash covered Hello 2.12.2 and GCC 15.2.0. To isolate the effect
of the source change, we built 2.12.2 with GCC 16, backporting the
string header guards needed to compile it. Eight of its 12 Mach-O
sections differed from 2.12.3. The compiler paths alone cannot explain
the change since June. This comparison uses the Nixpkgs SDK and tools.
The [Darwin stdenv build](../nix/darwin-stdenv/README.md) tests their
replacement separately.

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

The [prepared source check](../nix/darwin-stdenv/README.md#checking-the-source-builders)
at `9e4fe16` verified 48 trees and seven patch files for the Intel stdenv.
Nix recorded our recipes for 49 of these outputs. We replayed the other
six with the seed tools. Five trees and the patch for `adv_cmds` matched
the existing store contents.

The first comparison of Meson 1.10.2 reported a missing `test cases/python3`
directory in a temporary output. Building the same recipe under a new
output name reproduced the pinned tree hash with that directory present.
The original recipe then passed both on its own and in the batch of six.

On Arm the same check verified 46 trees and 12 patches. Nix recorded
our recipes for 35 outputs, including the libc++ headers and LLVM
23.1.7. We rebuilt the remaining 22 trees and one patch offline with
the Arm tools. All 23 matched, including the sources for XNU and TAPI.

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

At `721d791` all 57 steps of the signed shell build passed from a
[committed source archive](../scripts/package-source.py) on an Apple
M1 Pro running the Intel programs under Rosetta. GCC 10.5.0
built a 120-member core `libgcc.a`. The [goal test](../scripts/gcc10-goal-test.sh)
ran recursion and signed and unsigned 128-bit division. Both programs
returned 7. The link map showed `_divdi3.o` and `_udivdi3.o` from the
bootstrap archive.

The run took 55m 09s. See the [verification record](verification/shell-2026-12-29.json)
and [timings](PERFORMANCE.md). A later run at `620ef3c` was stopped
during step 55. The runs on [31 December](#31-december-2026) tested
the subsequent changes to memory allocation, temporary files and
executable padding.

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
  Clang, the SDK and the Darwin bootstrap tools. See the later
  [build with both files replaced](#building-gnu-hello-with-the-final-arm-stdenv).
* **Later GCC releases.** Individual builds reached GCC 10 and GCC 16.2.0.
  The [self-build and GNU Hello comparison](#rebuilding-gcc-16-with-itself)
  followed on 31 December.
