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
   Both processors use the Mach-O file format. Keep both compiler
   backends and [one linker driver](../native/macho-only.patch).
5. Clang's integrated assembler and LLD take over. Build the [compiler
   builtins and profiling archives](../native/compiler-rt.sh), then
   [libunwind, libc++abi and libc++](../native/runtimes.sh). The ABI objects
   go into libc++. It re-exports libunwind so an ordinary C++ link
   finds the same unwinder for throwing an exception and resuming it
   after cleanup. Test both paths on a worker thread across a library
   boundary.
6. On Apple silicon, [build a second Clang](../native/arm64.nix).
   The first Clang emits arm64 code. Its integrated assembler handles
   the assembly files. LLD links each program against the Arm libraries
   from step 5. The new TableGen programs run during the LLVM build.
   Rebuild the signing tool for Arm as well.
7. On both targets, use the first Clang to build [Bash](../native/tools.nix)
   and [the GNU tools](../native/gnu.sh). The older utilities were enough
   to build GCC. Nixpkgs also needs `install -t` for Darwin headers,
   `sed -E` for Python and `diff --strip-trailing-cr` for LLVM. Exercise
   those commands with only [the new programs](../native/gnu-tools.sh)
   on PATH.
8. [Build codesign_allocate](../native/codesign-allocate.sh) from the
   same cctools source as the assembler. Our first signer reserves
   space itself. When Nixpkgs rebuilds sigtool on Arm, the new signer
   calls this program to resize the signature after a file changes.
9. [Install the tools](../native/bundle.sh) and pass them to the [same
   Darwin stages](default.nix) as the pinned Nixpkgs. Nixpkgs builds
   its response-file helper with the new Clang and wraps the compiler.

### Where does the build change machines?

Before step 5 on Arm, [cross-compile a build shell](../native/arm64-stdenv.nix).
Bash needs to generate some of its own C code. Use `CC_FOR_BUILD` to make
the generators for Intel and `CC` to make the shell for Arm. An Intel Mac
can do this whole step because it never starts the resulting shell.

Nix now requests an `aarch64-darwin` builder. The Arm shell can start
the Intel Clang under Rosetta and run the Arm programs that Clang
produces. The first such tests link compiler-rt and record a profile.
Step 7 configures Bash again on Arm, so the installed shell benefits
from running its own configure checks.

Both shells use `/dev/fd` for process substitution. The Nixpkgs Xcode
project check uses `readarray` to split the expected hash. That read
intermittently hung on this Mac when Bash used a named pipe. The shell
test exercises the same operation.

## Run one step at a time

Both routes start from Intel hex0. Apple silicon uses Rosetta until
the first Clang can build Arm programs. The [independent arm64 seed](../stage0/aarch64)
has a different entry point. Start by inspecting the graphs offline.

```sh
scripts/audit-darwin-seed.py
scripts/inspect-darwin-stdenv.py
scripts/inspect-darwin-stdenv.py --system aarch64-darwin
```

If the source archives are already in the store, run
`scripts/inspect-darwin-stdenv.py --verify-store downloads` for Intel.
Add `--system aarch64-darwin` for Arm. This checks the original downloads
for the entire stdenv before building a compiler. Add `--timing "$log"`
to include the downloads for any test programs in that timing run.
For example, GNU Hello needs its own tarball. The later checks also
cover the trees that the bootstrap tools unpack and patch.

Use the guard for builds. Keep signing enabled. The guard counts
system-wide detached-signature lookups. It cannot count available Mach
vouchers. The [timing notes](../../docs/PERFORMANCE.md) explain the limits
of that measurement.

```sh
export NIX_MAX_JOBS=1 NIX_CORES=4
log=$(mktemp -d)
system=x86_64-darwin
build_seed() {
    scripts/guard-build.py --report "$log/$system-$1.tsv" -- \
        scripts/nix-bootstrap.sh --no-link --option substitute false \
        --option allow-import-from-derivation false -L \
        ".#packages.$system.seed-$1"
}
build_seed gcc46
build_seed gcc10
build_seed llvm
scripts/inspect-darwin-stdenv.py --system "$system" --verify-store llvm

# On Apple silicon, set system=aarch64-darwin here to build the Arm payload.
build_seed runtimes
build_seed file-tools
build_seed bootstrap-tools
build_seed bootstrap-unpack
scripts/inspect-darwin-stdenv.py --system "$system" --verify-store bundle
build_seed stage1-stdenv
build_seed stage1-check
scripts/inspect-darwin-stdenv.py --system "$system" --verify-store stage1 --installed
build_seed stage1-hello
build_seed stage-xclang-stdenv
build_seed stage2-check
build_seed darwin-stdenv
build_seed darwin-check
scripts/inspect-darwin-stdenv.py --system "$system" --verify-store final --final
build_seed darwin-hello
```

Each build includes its prerequisites. Stage xclang prepares the tools
for the first rebuild of Clang. The temporary compiler used in stage 2
needs only the X86 and AArch64 backends. Stage 3 builds the full set
of LLVM targets and the extra Clang tools, including clangd and
clang-tidy. Stage 4 uses that compiler to rebuild the remaining tools.
See the [complete list of steps](../../scripts/darwin-stdenv-stages.txt) and the
[verification record](../../docs/STATUS.md) for what has run.

On Apple silicon, run `build_seed runtime-check` with
`system=aarch64-darwin` to [repeat the runtime build](../native/arm64.nix).
The first Arm libraries let us link Clang itself. Now the Arm Clang can
build the same libraries. The check compares the archives byte for byte.
The shared libraries record their own store paths, so it compares the
contents of every section and the symbol tables instead. This extra
build is independent of the Nixpkgs stages.

Both [LLVM rebuilds](llvm.nix) run on the machine they target. LLVM
installs `llvm-tblgen` in `$out/bin` and records that directory
in `LLVMConfig.cmake`. Clang and LLD look there for the generator.
Clang builds its own generators as well. This lets the bootstrap skip
a separate TableGen build. The final Nixpkgs package set still provides
the full TableGen package, including `mlir-tblgen`.

The full Clang build installs its analysis scripts in a separate
`python` output. For example, `analyze-build` looks up `../lib/libscanbuild`
relative to its own path. Keep the Python modules, the programs in
`libexec` and the report viewer's data with those scripts. This also
keeps Python out of the compiler's runtime dependencies. Both targets
use the Python implementation of `scan-build` here. The Arm pin
already omits the older Perl implementation.

`intercept-build --override-compiler` records the commands that compile
a project. It sets `CC` and `CXX` to two wrappers. The wrappers run
the compilers and record their arguments in a compilation database.
Like `scan-build-py`, [find them relative to the installed script](scan-build-wrappers.patch)
so users can keep `libexec` off their search path.

The optional `--verify-store` checks need the build tools and source
archives even after the compiler can run on its own. For a
[timed run](../../docs/PERFORMANCE.md#measuring-the-nixpkgs-handoff),
set `NIX_KEEP_INPUTS=1` to keep them until the audit is complete.
For each ordinary build, the local Nix database must
record the expected derivation and mark the result as locally trusted.
Two fetchers may have supplied the same fixed output. In that case the
bytes must still match the selected hash. Finally, `nix store verify`
checks the contents of every output against the database. This check
relies on the local Nix installation and its records.

With `--timing`, you can name a step from that run. For example, pass
`--verify-store seed-gcc10` while the first Clang is building. The audit
matches the saved plan against the checkout before checking the store.
Clients such as `seed-stage1-check` and `seed-darwin-hello` have their own
build inputs. The audit checks that each client requests the expected
stdenv and follows the client's dependencies too.

The distinction matters for the final compiler. `--verify-store final`
follows the inputs used to build it, all the way back to hex0. For a
package with several outputs it checks those the recipe requested.
For example, a linker may need LLVM's libraries without its Python
modules. Two stages that unpack the same fixed source must agree on
its hash and how to compute it. `--final` follows the references that
remain in the installed stdenv. That smaller set must exclude the
bootstrap tools.

The [same program](check.nix) exercises the stage 1, stage 2 and
final compilers. Clang compiles a C function to LLVM bitcode with
`-flto`. The function calls CoreFoundation to return 40. A native
Objective-C object defines a category on Foundation's `NSNumber`.
Its method adds two. Both objects go into one archive.

The client requests the C function by name, so the linker must turn
its bitcode into machine code. No symbol requests the category.
The linker needs `-ObjC` to find it. An Objective-C++ block calls
the method and the client prints 42 through `std::cout`. Stage 1 uses
the seed libc++. Stage 2 and the final environment use the system
libc++ named by the Apple stub.

Darwin records the provider of each imported symbol. The runtime test
uses `llvm-nm -m` to check that libc++ calls `__Unwind_RaiseException`
in the seed libunwind. As the exception leaves the library and then
the client frame, both destructors must run in order. Both images
must import `__Unwind_Resume` through the same libc++ re-export.
The client uses the driver's defaults. The library links `-lc++` before
`-lm -lpthread` because the SDK aliases both to libSystem, which also
supplies an unwinder.

GNU Hello exercises the full Nixpkgs package recipe, including its
tests and install checks. Its Darwin link flags request `-liconv`.
The first SDK does not propagate that library yet, so this check adds
the GNU libiconv that stage 1 already builds for gettext. Nix checks
that the installed program can reach only itself and libiconv in
the store. It may still call libSystem on the Mac.

Nixpkgs normally builds Perl to build libxcrypt, then links a second
Perl against that library. [Stages 1 and 4](build-perl.nix) each build
one interpreter with their own compiler. Autoconf, Automake, sed and
Texinfo can all use it without crypt support. Stage 1 also uses it
for the gettext module in help2man. Neither interpreter enters the
finished stdenv. The public package set still builds Perl with libxcrypt.

Python 3.14 requests OpenSSL 3.5 by name. The Darwin tools ask for
the default version, which is also 3.5 on the pinned Arm revision.
Set [`no-docs`](../../docs/PERFORMANCE.md#installing-openssl-in-stage-1)
on that version so both use the same build. Stage 3 builds OpenSSL
again and installs its documentation. Both stages run the upstream
tests. On Intel we use the [same parallel test settings](openssl-checks.nix)
as the Arm pin.

The Intel pin asks re2c to generate Ninja's lexer and dependency file
parser. The [general driver](../../docs/PERFORMANCE.md#generating-ninjas-parsers-on-intel)
can select a language with `--lang`. This also lets the upstream
test script exercise the other languages with a single executable.
The Arm pin builds Ninja from the C++ files in its release.

The optional `--installed` check runs on the Mac after the build.
It follows the bundle's store references to find helpers such as
`libexec/coreutils/libstdbuf.so`. Every link must stay inside that set
of paths. Scripts must use the packaged Bash.

The bundle has one target architecture. LLVM 21's `llvm-otool` can
show only the host slice of a universal file even with `-arch all`.
Read the outer header first. For programs and libraries, require a
single Mach-O image. Verify its signature with Apple's `codesign`
before using the new `llvm-otool` to check its architecture and imports.

For a static library, require an ordinary archive. Ask `llvm-objdump`
for both the member list and the Mach-O headers in one pass. It can
skip a bitcode member when printing object headers. Apart from the
symbol index, every member must have a header for the target CPU.

With `--verify-store` and `--installed`, `store.sdks` lists the prepared
SDKs used up to the selected step. The audit follows each SDK's links
within its own closure and reads every regular file, including files
without execute permission. It rejects static archives. Files with a
zero byte must have both the suffix and the header of Swift documentation,
an optimization record or a binary property list. This check covers
the [prepared trees](../darwin-sdk/README.md), after the build has
removed compiled code from the Apple distribution.

The audit runs the stage 1 program in a clean environment. Check
`loadedStoreLibraries` for the two files dyld loaded from the store,
libc++ and libunwind. Foundation also brings in Apple's system libraries.

To compare with stage 2, use the log directory from a
[timed stdenv build](../../docs/PERFORMANCE.md#measuring-the-nixpkgs-handoff).

```sh
scripts/inspect-darwin-stdenv.py --system "$system" --timing "$logdir" \
    --verify-store seed-stage2-check --installed
```

This also runs the stage 2 program. It must have no store references
and load no libraries from the store. Each compiler's own
`llvm-profdata` must report one call to `main`. Repeat with
`seed-darwin-check` for the final compiler.

For either check, `store.toolchain` describes the installed stdenv
that compiled the program. The audit checks the signatures and
architecture of its programs and shared libraries. It follows symlinks
and checks that script interpreters in the store belong to the same
closure. `hostInterpreters` lists scripts with an interpreter outside
the store. A script can name `/bin/sh` even if a build always invokes
it through the packaged Bash.

Read `libraries` and `runPaths` for the names recorded in the Mach-O
load commands, including those of the test program. The audit follows
ordinary, weak and reexported imports. Each must name a library in the
closure, in `/usr/lib` or in a system framework. A library's own install
name can be relative. The only relative search path accepted here is
`@executable_path/../lib`. The audit also rejects an embedded dyld
environment or a dynamic linker other than `/usr/lib/dyld`. Running
the test program separately checks what dyld actually loads.

To check GNU Hello itself, select `seed-stage1-hello` or
`seed-darwin-hello` with the same options. The audit finds libiconv
in the build plan, checks that the installed closure contains just
Hello and that library, then runs Hello with an empty search path.
The greeting must be `Hello, world!` and dyld must load the expected
libiconv. The first stage supplies GNU libiconv explicitly. The final
stdenv supplies Darwin's version.

### Checking Hello's downloader after a cache hit

Stage 1 uses Nix's built-in downloader. The final Hello recipe uses
curl. Both ask for the same file with the same hash, so Nix can build
Hello twice without ever building curl. The full store audit also
checks the tools the second recipe requested.

After the [timed build](../../docs/PERFORMANCE.md#measuring-the-nixpkgs-handoff),
use its plan to build just those inputs offline. Keep this work separate
from the time to compile Hello.

```sh
scripts/inspect-darwin-stdenv.py --system "$system" --timing "$logdir" \
    --verify-store downloads > "$logdir/downloads.json"
jq -r '.store.fetcherInputs[]' "$logdir/downloads.json" > "$logdir/fetcher-inputs"
if [ -s "$logdir/fetcher-inputs" ]; then
    scripts/guard-build.py --report "$logdir/fetcher.tsv" -- \
        xargs scripts/nix-bootstrap.sh --offline --out-link "$logdir/fetcher" \
        --option substitute false --option allow-import-from-derivation false \
        < "$logdir/fetcher-inputs"
fi
scripts/guard-build.py --report "$logdir/plan-guard.tsv" -- \
    scripts/inspect-darwin-stdenv.py --system "$system" --timing "$logdir" \
    --verify-store plan --installed --final > "$logdir/verified.json"
```

### Verifying every timed step

The last command follows all the steps in `plan.tsv`. For example,
the final compiler can build Hello without using the Hello built in
stage 1. Selecting just `seed-darwin-hello` would miss that first program.
`--verify-store plan` checks each shared store path once and keeps the
curl recipe for the shared archive. If `sourceBuildsToCheck` still
names that archive, Nix recorded a different fetcher. Building curl
offline does not fetch the file again.

With the [11-step plan](../../scripts/darwin-stdenv-stages.txt),
`--installed` runs three compiler tests and two copies of Hello. The
stage 1 test uses the tools in the original payload. Read its result
under `installed` and the other four under `store.clients`. Use
`stages.tsv` to see which builds completed during this run and
`cache.tsv` to see which outputs were already present at the start.

```sh
jq '.installed.stage1Program, (.store.clients | map_values(.program)), .final' \
    "$logdir/verified.json"
```

Signing covers programs and shared libraries. Static libraries need
a different check. For each archive, compare the member list with
the Mach-O object headers. Only the symbol index may lack a header.
The report counts archive members in `objects` and standalone files
such as `crt1.o` in `looseObjects`. It also lists
[gettext's Java probe](../../docs/STATUS.md#what-else-can-the-linker-read).

To test the downloader itself, ask Nix to repeat the final fetch.
This step needs network access. Nix compares the downloaded bytes
with the pinned hash and the existing archive. Keep the log because
the store can still name the first fetcher after a successful replay.

```sh
fetch=$(jq -r '.store.sourceBuildsToCheck[].requested |
    select(endswith("-hello-2.12.3.tar.gz.drv"))' "$logdir/verified.json")
if [ -n "$fetch" ]; then
    scripts/guard-build.py --report "$logdir/refetch.tsv" -- \
        scripts/nix-bootstrap.sh --rebuild --no-link -L --option substitute false \
        --option allow-import-from-derivation false "$fetch^out" > "$logdir/refetch.log" 2>&1
fi
```

## Leaving the bootstrap tools behind

The first and second builds of Clang have the same package name.
Only the second belongs in the finished environment. The graph check
matches each permitted output to the first stage that needs it. For
example, stage 2 needs the first rebuilt Clang, while stage 4 needs
the second. The package, output and stage must match the upstream
plan. Setup scripts must keep their exact store paths.

After building the final stdenv, use `--final` to follow its store
references. The closure must contain the final compiler wrapper and
stay within the checked list. This also catches references to the
individual tools behind the bootstrap symlinks.

### Can the installed compiler still build a program?

The [closure check](../../scripts/check-darwin-closure.sh) starts the
installed Bash with an empty search path. Only programs in the stdenv's
runtime closure may run during compilation. The sandbox blocks network
access and reads from other store paths, `/bin`, `/usr/bin` and Apple's
developer directories. First check that Bash cannot run `/usr/bin/true`
or read `/bin/sh` or the stdenv recipe. Then source `setup` to get the
compiler and SDK.

Use the path from a timed build or pass the result link of a
`seed-darwin-stdenv` build. Keep the derivation so the check can find
the shell before entering the sandbox.

```sh
env_path=$(awk '$2 == "seed-darwin-stdenv" && $6 == 0 {print $12}' "$logdir/stages.tsv")
scripts/guard-build.py --report "$logdir/closure.tsv" -- \
    scripts/check-darwin-closure.sh "$env_path"
```

Clang compiles a C function with `-flto`. Check for the bitcode header
before archiving the object. Otherwise an ordinary object could hide
a missing LTO library. The C++ program catches an exception, then calls
the function from the archive. Outside the sandbox, verify the signature
and run the program with an empty search path. It must print 42. Repeat
with `seed-stage2-stdenv` to check the temporary compiler. The permitted
store paths depend on the stage.

### Can Nix build Hello without the host shell?

Nixpkgs adds `/bin/sh` to Darwin builds. Nix can also grant access
through its sandbox settings. After the last timed step, keep the
build inputs and [repeat Hello](../../scripts/check-darwin-hello.sh)
with both permissions removed.

```sh
scripts/guard-build.py --report "$logdir/hello-shell.tsv" -- \
    scripts/check-darwin-hello.sh "$logdir"
```

The [probe](hello-without-sh.nix) tries to read `/bin/sh`, `/bin/bash`
and `/usr/bin/true` before unpacking the source. If any read succeeds,
the build stops. Otherwise Hello builds with the same inputs. The two
installations must have identical Nix archive hashes. This tests the
last package only. The earlier stages still have their own permissions.

## Using the final package set

`seed-stage1-hello` exercises the first compiler wrapper. At the other
end of the seven stages, `seed-darwin-hello` builds the unmodified
GNU Hello package. The timer uses this name to select the same seed
as the preceding stages, even in a fresh run.

The plan compares Hello's command, arguments and environment against
stock Nixpkgs. It substitutes package and output names for store paths
that change with the compiler. It also checks the names, requested
outputs and direct source files of each additional build. The two
plans must request the same fixed inputs, including those the stdenv
already downloaded. These checks also cover the tools used by curl.

For an ordinary build, `lib.darwinPackages` exposes the whole final
package set. To see what remains to build, choose `aarch64-darwin` or
`x86_64-darwin` and ask for the same package.

```sh
system=aarch64-darwin
scripts/nix-bootstrap.sh --dry-run --offline --option substitute false \
    --option allow-import-from-derivation false ".#lib.darwinPackages.$system.hello"
```

To build it, use the same guard as for the individual stages.

```sh
log=$(mktemp -d)
scripts/guard-build.py --report "$log/$system-hello.tsv" -- \
    scripts/nix-bootstrap.sh --out-link "$log/hello" --option substitute false \
    --option allow-import-from-derivation false -L ".#lib.darwinPackages.$system.hello"
"$log/hello/bin/hello"
```

In another flake, an input named `bootstrap` gives you
`bootstrap.lib.darwinPackages.${system}.callPackage` for your own
recipes. The bootstrap audit covers the stdenv used to build a package.

### Which bootstrap does a package use?

Trace one or more attributes without starting a build. Add
`--timing "$logdir"` to select a timed compiler.

```sh
scripts/inspect-darwin-stdenv.py --system "$system" \
    --package hello zlib darwin.sigtool nix > "$log/packages.json"
jq '.packages | map_values({recipes, reachesFinalStdenv})' "$log/packages.json"
jq -r '.packages.nix.additionalFixedOutputs[]' "$log/packages.json" |
    grep -E -- '-(go1|rust-1).*darwin.*tar'
```

Each package must lead back to both seed files. The inspector rejects
the URLs and hashes of the stock bootstrap files anywhere in the plan.
Hello needs the final stdenv. The bootstrap already built zlib with an
earlier compiler, so zlib reaches the seed without going through the
final stdenv.

Review the [package's own inputs](../../docs/STATUS.md#which-packages-use-the-new-bootstrap)
as well. `additionalFixedOutputs` lists fixed-output recipes outside
the final stdenv plan. They can supply source code, data or programs.
For example, building Nix brings in a prebuilt Rust compiler.

### Reusing a timed compiler

A [fresh run](../../docs/PERFORMANCE.md#measuring-the-nixpkgs-handoff)
changes the store name of hex0. Even with identical seed bytes, the
new path changes every compiler that depends on it. To use those
compilers in another flake, take `system` and `seed_tag` from the run's
`hardware.txt`. With the same bootstrap revision and inputs, this
expression selects the package set that built `seed-darwin-hello`.

```nix
{ bootstrap, system, seed_tag }:
let
  pkgs = bootstrap.lib.darwinPackagesWithTag system seed_tag;
in
pkgs.callPackage ./package.nix { }
```

Compare `pkgs.hello.drvPath` with the `seed-darwin-hello` row in
`plan.tsv`. An empty tag selects the ordinary `lib.darwinPackages`
set for that system.

## Keeping the linkers consistent

Clang records a linker version when CMake configures its driver.
The seed uses LLD to link that driver. The driver itself will use
ld64. Probing the seed wrapper gave Clang the version `64.` and
the Arm compiler rejected it while building compiler-rt. Set
[`CMAKE_LINKER`](llvm.nix) to the freshly built ld64 so Clang can
ask it directly. The version in the package name can differ from
the one printed by `ld -v`.

Rosetta can ask the system to look up a detached signature for each
unsigned configure probe. Both [LLD builds](../native/sign-intel.patch)
and both [ld64 builds](ld64-sign-intel.patch) in the opt-in Intel
stdenv sign macOS executables and libraries when linking. Explicit
signing options still take priority. Each ld64 build checks its own
load commands and those of a freshly linked program before the next
stage uses it. Keep the guard enabled for the whole build.

The linker writes a UUID so a debugger can find the matching debug
symbols. It also records where `dsymutil` can find each object. A
longer build directory makes that map larger and moves the signature.
Even after `strip -S` removes the map, two copies of the same program
can have different UUIDs.

ld64 already leaves the debug map out of the UUID calculation. The
[final linker](ld64-debug-map.patch) also leaves out the location and
size of the signature and the space reserved for it. It then signs
the image, including the new UUID. The [link test](ld64.nix) varies
the directory length and compares the stripped programs byte for byte.

An Arm program linked under Rosetta passed signature verification but
failed at launch with an invalid page in `__LINKEDIT`. A byte-for-byte
copy ran. We saw this with the seed LLD and again with the Intel LLD
built by Nixpkgs. Mapping the output file before signing can leave the
kernel with a stale signature.

Both Intel LLD builds use the same [LLVM patch](../native/atomic-output.patch)
to finish the image in memory, write it to a new file and rename it
over the old one. This matters when configure tests reuse the name
`conftest`. An open descriptor still reads the old bytes. The next
launch gets the new program.

The compiler wrapper normally uses ld64. To check LLD too, run
`--verify-store seed-darwin-check --installed` with the timing directory.
The audit asks Clang to use the final `ld64.lld` directly. It keeps
`conftest` open during the link and reads the previous contents through
that descriptor. It then opens the new program by name, checks its
signature and architecture and launches it.
On Apple silicon a native Python checking the Intel build also tries
an Arm program. See `store.toolchain.lldTargets` for the targets that ran.

When Nixpkgs builds ld64 it requests a 32 MiB main thread stack.
The [first linker](../native/stack-size.patch) checks the size against
the target page size and writes it into `LC_MAIN`. Inspect that field
after stripping. Under Rosetta the stack size reported by the running
program can differ from the size requested by the linker.

Some packages embed store paths in their programs. For example, jq
records the paths to its manuals in its configure flags. Replacing
those paths after linking changes signed bytes. Use the first signer's
Nixpkgs shell functions to sign the edited Intel programs again.
The Arm hooks already do this.

Libtool tests `-single_module` by looking for the flag in the linker's
diagnostics. A deprecation warning sends its C++ library build through
`ld -r`, which Mach-O LLD does not implement. The [seed linker](../native/single-module.patch)
accepts that one flag silently because it already builds a single
module. The caller can then link the shared library in one pass.

On Intel, GMP's `add_nc` and `sub_nc` jump past a second entry point
with `jrcxz`. That instruction has just one byte for the distance.
Clang leaves the linker a one-byte branch relocation because the two
entries can move independently. LLD expects four bytes. The [stage 1
patch](gmp-alt-entry.patch) marks the second entry with `.alt_entry`,
so the assembler can compute the distance itself. The next GMP build
uses ld64, which accepts the original one-byte relocation.

A static archive has no Mach-O header of its own. LLVM 21 can create
a universal archive, but `llvm-lipo -archs` treats a single-architecture
archive as bitcode and crashes. The [archive reader](../native/lipo-archives.patch)
uses the same member inspection for creating, listing and checking
slices. Run it on the first C library before linking its client.

The Intel SDK also includes eight startup objects from Apple's Csu.
Here the build really does need a single relocatable object per rule.
Each rule combines assembly with at most one C file. The
[stage 1 Makefile](csu.patch) asks Clang for assembly in the original
input order and assembles the result once. The assembler preserves
the private symbols needed by the final linker.

Apple's libiconv re-exports libcharset. After installation, the build
changes the library path in `LC_REEXPORT_DYLIB` and strips the file.
The seed uses [LLVM's Mach-O writer](../native/reexport-dylib.patch)
for both operations. After the first rebuild, cctools changes the path
and LLVM still strips the library. The fixup hook tolerates files that
cannot be stripped, so the [stage 2 and final checks](check.nix) ask
each rebuilt `strip` to write a copy. Check the install name and
[load that copy](check-reexport.c) with `RTLD_FIRST`. This lets dyld
find `locale_charset` through a re-export while excluding symbols
from ordinary dependencies.

The [link test](../native/check-bin-links.sh) puts the only function
in a second library. The first library has no code of its own, so the
writer and signer must keep its header mapped even without sections.
The client links against the first library alone.

## Which library supplies a conversion?

Clang can turn a cast from `float` to `_Float16` into a call to
`__truncsfhf2`. Both libSystem and compiler-rt export this helper.
Darwin passes its result as 16 bits in an integer register. Declaring
the result as `_Float16` puts it in a floating-point register. The two
versions have the same symbol name and link successfully.

The [first runtime build](../native/compiler-rt.sh) therefore links the
[same caller](../native/check-builtins.c) twice. First let Clang choose
its libraries. Then put the new archive before libSystem and check the
link map. Apple silicon usually converts halves in hardware, so the
caller also tests the helpers directly.

The bfloat helpers use floating-point registers. The
[later builds](compiler-rt-types.patch) check whether the compiler
understands `__bf16` by compiling a function. Linking that function
could already require the helper we are about to build.

## Following a source

Consider the first build of LLVM. The stock fetcher runs curl from the
binary bundle. Nixpkgs pins the unpacked source tree. A Git archive can
change its compression without changing that tree.

1. The [shared manifest](sources.txt) records the byte hash, preparation
   step and URL for each common input. The two Nixpkgs revisions also
   need [Intel](intel-sources.txt) and [Arm](arm64-sources.txt) inputs.
   The [fetcher](fetch.nix) asks Nix to check those bytes before the seed
   tools read them.
2. Seed gzip and tar remove the outer directory. The [USTAR patch](../file-tools/ustar.patch)
   joins directory prefixes to member names, including names that fill
   all 100 bytes. For source patches, [Gawk](patch.awk) keeps
   the requested files and strips Git metadata. One update removed the
   locale tools, so that patch is reversed. The ten Debian UnZip patches
   share one archive. Each has its own Nixpkgs hash.
3. Nix checks the result against the original Nixpkgs output hash.
   If an archive is recompressed, update its transport hash only after
   verifying that the final tree still matches.

Simple downloads already carry their byte hash. Use the first resolved
HTTPS URL where possible. For GNU config, BMake and DarwinTools, the
[fetcher](fetch.nix) selects a mirror with the same bytes. The Intel
UnZip recipe takes one Debian patch with its mail header intact. The
Arm recipe removes mail headers. Both use the same source archive.

The stage 4 signer is easy to miss. Apple silicon needs it to build
the stdenv. On Intel a package such as Node.js can be the first to ask
for `darwin.sigtool`. The [plan](default.nix) evaluates that package on
both systems and checks that its source tree has the same store path
as in stock Nixpkgs. The [source audit](../../scripts/inspect-darwin-stdenv.py)
includes the signer's archive even when Hello can build without it.

### Checking the source builders

Nix can reuse an unpacked tree even when a different program produced
it. This can hide a broken unpacker or patch filter. Once the stdenv
sources are ready, check them and the tools that prepared them. Use
the same system and, for a timed build, the same `--timing` directory.
Check the final Hello fetcher separately with `--verify-store seed-darwin-hello`.

```sh
log=$(mktemp -d)
scripts/inspect-darwin-stdenv.py --system "$system" \
    --verify-store prepared > "$log/sources.json"
jq '.store' "$log/sources.json"
```

`preparedSources` counts fixed outputs that need another build first.
`sourceBuildsToCheck` lists those for which Nix records a different
recipe or cannot confirm a local build. Their hashes have already
passed. Ask Nix to repeat the requested recipes and compare the outputs.

```sh
jq -r '.store.sourceBuildsToCheck[].requested + "^out"' \
    "$log/sources.json" > "$log/recipes"
if [ -s "$log/recipes" ]; then
    scripts/guard-build.py --report "$log/replay.tsv" -- \
        xargs scripts/nix-bootstrap.sh --offline --rebuild --no-link \
        --option substitute false --option allow-import-from-derivation false \
        < "$log/recipes" > "$log/replay.log" 2>&1
fi
```

Keep the rebuild log. A successful comparison can leave the original
producer in the store database.

### What binary data comes with the sources?

A linker can use an object file even if the file has no execute bit.
The report checks the first 512 bytes of each regular file for a
Mach-O, universal binary, archive or LLVM bitcode header. Universal
binaries and Java classes can share the same magic number. The report
also lists files with an execute bit or an `.exe` suffix and a zero byte
in that prefix. It checks that links resolve within each source tree.

```sh
jq -r '.store.binaryCandidates[] | [.kind, .executable, .path] | @tsv' "$log/sources.json"
```

Review the list when changing a pin. For example, LLVM supplies
objects and programs to test its object readers. The inventory reads
the prepared fixed outputs without running the files. It cannot say
which files a build uses or see inside archives unpacked later.

## Keeping one LLVM source tree

LLVM, Clang, LLD and compiler-rt use different parts of the same
release. Nixpkgs normally makes a separate store copy of each selection
before unpacking it in another build directory. Instead, [run the same
copy commands](llvm.nix) during each component's unpack phase. This
keeps the project layout, including Polly under `llvm/tools`, and
preserves source timestamps. The build still needs space for its own
writable tree.

## What the comparison establishes

The counts include each stdenv itself. Both routes keep the seven
stages of the corresponding Nixpkgs revision.

| Target | Stock derivations | With seed tools | Stock fixed outputs with the same path, hash and mode |
| --- | ---: | ---: | ---: |
| Intel | 505 | 650 | 141 of 153 |
| Apple silicon | 516 | 670 | 157 of 169 |

On each target, 12 fixed outputs change. They supply the stock bootstrap
files, SDK extractions, cpio, pbzx, patchutils and libxcrypt. The new
graph counts raw downloads separately from prepared outputs.

The [comparison](../../scripts/inspect-darwin-stdenv.py) distinguishes
the first TinyCC environment from the later Clang environment by their
inputs. It follows the first wrapper to Clang, the SDK and the response
helper. It checks which tools and libraries the payload installs. Every
later builder must use a shell from the selected target's stages or the
Nix builtin downloader. The comparison rejects the URLs and output
hashes of both stock bootstrap files. It also checks files that Nix
copies straight into the store. They have no builder to inspect.
Each must be a regular text file. In the stdenv only the two OpenSSL
builds request local networking. The final Hello fetcher adds curl and
another OpenSSL build with the same permission as in the pinned Nixpkgs.

Nix checks the runtime dependencies when it installs each output.
The [unpacker](../native/bootstrap-files.nix) can keep the file tools.
The bundle can also keep LLVM, the signer, compiler-rt and the C++
runtime. The SDK, GCC, CMake and Python serve only at build time.
A link to any of them through another program also fails the check.
The final stdenv must still forbid references to the bootstrap tools.

The host kernel, dyld, libSystem, Nix and the [early host
utilities](../stage0/host-tools.nix) remain trusted. The SDK comes from
Apple. The normal flake packages and compiler wrapper tests still use
their original toolchain.
