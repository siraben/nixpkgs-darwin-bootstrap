# Building before stdenv

[default.nix](default.nix) evaluates with Nix alone. Start with a seed,
its assembly listing and the source of the next tool. Each derivation
names its own builder. No flake, Nixpkgs checkout or bootstrap tarball
is needed to evaluate this graph.

From the repository root, audit the inputs before building. The launcher
runs locally with the sandbox on, disables substitution and limits host
paths for this invocation. The audit and log monitor run outside the build.

## Intel

```sh
scripts/audit-stage0.py gcc46
scripts/audit-stage0.py bash
scripts/audit-stage0.py file-tools
log=$(mktemp -d)
scripts/guard-build.py --report "$log/guard.tsv" -- \
    scripts/nix-stage0.sh gcc46 bash file-tools -L --max-jobs 1 --cores 4
```

On Apple silicon the Intel programs run under Rosetta. For a shorter
build, select any output below. [The manifest](../../steps/manifest)
assigns the same shell recipes to stages in both builds. Read its first
column for the execution order and its second for the Nix derivation.

| Output | Steps | What it builds |
| --- | --- | --- |
| `raw` | 01 | Reassemble hex0 from its listing and check the fixed output |
| `tools` | 02–14d | Assemblers, M2-Planet, Mach-O signer, checksum and patch tools |
| `mes` | 15–20 | Mes, Nyacc and the first MesCC program |
| `libc` | 21, 25 | Compile the C library in two passes |
| `libc-tcc` | 26 | Extend that library for TinyCC |
| `tinycc-m1` | 22–23 | Compile TinyCC with MesCC, independently of the library |
| `tinycc` | 27–42 | Link the two branches, then rebuild TinyCC until two generations match |
| `cc` | 43–44b | Install a C driver and rebuild its link tools |
| `make` | 45 | GNU Make |
| `text-tools` | 45b | sed, grep, yacc and Gawk |
| `gcc46-frontends` | 46–48 | GCC 4.6 C and C++ front ends and drivers |
| `gcc46` | 49–52b | Bootstrap libgcc, G++ and static libstdc++ |

Several tools can build without waiting for GCC. M2-Planet builds
`expand-response-params` before Mes. Once TinyCC has built Make, the
[graph](default.nix) splits again.

| Output | What the preceding tools make possible |
| --- | --- |
| [`coreutils`](../coreutils) | Make and TinyCC build 61 Coreutils programs. |
| [`byacc`](../byacc) | Gawk regenerates the Berkeley Yacc parser skeleton. |
| [`file-tools`](../file-tools) | gzip and tar unpack a test archive. cmp and diff check the result. |
| [`bash`](../bash) | gzip and tar unpack Bash 5.3. Berkeley Yacc generates the parser after applying the 20 patches. |

The [Nixpkgs wrapper test](../darwin-stage0.nix) uses the response-file
helper on both architectures. On Intel it also selects Make, Coreutils
and text utilities by name. Adding a stage's entire `bin` directory
would put its earlier compiler on the search path. The test still uses
the Nixpkgs shell, compiler and SDK.

The [builder](builder.sh) checks for conflicts when two parents supply
the same path. It keeps the inputs needed by later stages and discards
temporary objects.

### Where Apple utilities enter the build

The [audit](../../scripts/audit-stage0.py) checks each stage's
[host permissions](host-tools.nix) separately. Read `firstHostRequests`
to find where a path first becomes available on each branch. For example,
Mes asks for tar to unpack its sources. The earlier assemblers have no
such permission. Apple's tar unpacks the sources of gzip, GNU tar and
Diffutils. The next step, building Bash, uses the new gzip,
tar, cmp and diff along with the `install` and `sort` from Coreutils.
Its builder still requests the system shell and runtime, `mktemp` for
the compiler driver and `uname` for configuration.

A declaration shows what a builder can access. It cannot tell which
commands actually ran.

To observe a search along `PATH`, rebuild just the stages of interest
with [tracing](trace.nix). Their inputs come from the ordinary graph.

```sh
log=$(mktemp -d)
scripts/guard-build.py --report "$log/trace.tsv" -- \
    scripts/nix-stage0.sh --trace tools mes --no-link --max-jobs 1
```

The [wrappers](trace.sh) sit after the tools built from source and before
`/usr/bin` and `/bin`. Each reports its first use in that stage. For
example, `host dd 02-hex1.sh` records a call to Apple's `dd` while building
hex1. `host mkdir builder` records a call outside the numbered steps.
Use `nix log` on the printed store path to read a cached run.

This records searches for the declared utilities. An absolute path, a
shell builtin or a program that resets `PATH` can bypass the wrappers.
Keep the original permissions audit alongside the trace.

### First calls to Apple utilities on Intel

At `920b1f2` we traced all 16 builders after hex0. The wrappers saw 36
different commands. Read each row as the first use on that branch of the
[build graph](default.nix). Bash and GCC each call `uname` because neither
build depends on the other.

| Builder or [step](../../steps/manifest) | First commands found on the host |
| --- | --- |
| Tools builder outside the numbered steps | `cmp`, `ln`, `mkdir`, `rm` |
| 02 · hex1 | `chmod`, `cp`, `dd`, `wc` |
| 06 · Mach-O patcher | `install` |
| 08 · M2-Planet | `grep` |
| 08b · sign the tools | `mv` |
| 14d · check the tools | `cat` |
| 15 · unpack Mes | `tar` |
| 21 · build the C library | `tr` |
| 28 · compile TinyCC | `od` |
| 44 · install the compiler driver | `mktemp`, `readlink` |
| 44b · rebuild the tools | `basename`, `cksum`, `dirname` |
| Coreutils | `stat` |
| Bash | `uname` |
| 48 · GCC 4.6 | `diff`, `echo`, `env`, `expr`, `find`, `hostname`, `ls`, `pwd`, `rmdir`, `sleep`, `sort`, `touch`, `true`, `uname`, `uniq` |

The trace skips the shells and libSystem. Of the other 45 names allowed
by the recipes, nine never appeared directly. On this Mac `tar` links to
`bsdtar`, so a call to `tar` needs permission for both paths. The remaining
names were `comm`, `cut`, `date`, `head`, `printf`, `tail`, `test` and `xargs`.

We first removed those eight paths in a separate checkout of
`dd3acb1`. Nix rebuilt the 14 affected outputs
from Mes through GCC 4.6 with sandboxing on and substitutes off. All 14
passed `nix store verify`. The signed drivers and compiler front ends,
`libgcc.a`, `libgcov.a`, `libsupc++.a` and `libstdc++.a` matched byte for
byte.

Changing a permission also changes the store paths of later builds.
For example, Coreutils embeds the directory for `charset.alias` in
`printf`. After accounting for that directory, every byte before the
signature matched. Both signatures verified.

The [recipes](host-tools.nix) and [audit](../../scripts/audit-stage0.py)
now omit all eight paths. This restricts access to programs on disk.
The shell still has builtins such as `printf` and `test`.

## Apple silicon

```sh
scripts/audit-stage0.py --system aarch64-darwin expand-response-params
log=$(mktemp -d)
scripts/guard-build.py --report "$log/arm.tsv" -- \
    scripts/nix-stage0.sh --native --out-link "$log/arm" m2 return42 expand-response-params
scripts/guard-build.py --report "$log/intel.tsv" -- \
    scripts/nix-stage0.sh --native --from-amd64 --out-link "$log/intel" m2 return42 expand-response-params
cmp "$log/arm" "$log/intel"
cmp "$log/arm-1" "$log/intel-1"
cmp "$log/arm-2/bin/expand-response-params" "$log/intel-2/bin/expand-response-params"
```

The first build uses the arm64 seed. The second uses Rosetta to run
the Intel seed on the same arm64 listing. Distinct seed names keep
Nix from reusing one route for the other. Compare the results in
argument order, starting with the compiler itself.

In [the native graph](aarch64/default.nix), the seed builds hex1, hex1
builds hex2 and hex2 builds M0, catm and a Mach-O writer. Before the
writer exists, each listing includes a header, padding and the digest of
one 16 KiB page. The writer then packages larger programs. M0 assembles
[the first C compiler](aarch64/cc.M1). It compiles M2-Planet, which
rebuilds itself twice. [compare.c](aarch64/compare.c) publishes the
compiler only when the two nonempty images match.

The native builders use libSystem and dyld. They need no shell, SDK,
external linker or signing command. The current endpoint is the
response-file helper used by Nixpkgs' compiler wrapper.

On Apple silicon, [the launchers](../../scripts/nix-rosetta-paths.sh)
allow the translator and the dyld cache directories for the installed
OS and Rosetta images. The sandbox needs both the paths dyld requests
and the paths those symlinks resolve to.

## Reading the audit

[The audit](../../scripts/audit-stage0.py) walks build dependencies,
including fetchers and source files absent from the runtime closure.
It checks seed identity, permitted builders, host paths, parent edges
and fixed downloads. It also looks for unexpected binary inputs.
Agreement between successive compilers checks reproducibility. Source
provenance and compiler correctness still require separate review.
