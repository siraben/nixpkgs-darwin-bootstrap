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
log=$(mktemp -d)
scripts/guard-build.py --report "$log/guard.tsv" -- \
    scripts/nix-stage0.sh gcc46 coreutils -L --max-jobs 1 --cores 4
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

Two branches feed Nixpkgs directly. M2-Planet builds
`expand-response-params` before Mes. Make and TinyCC build
[Coreutils](../coreutils) alongside the text tools. The
[stdenv experiment](../darwin-stage0.nix) selects these programs by
name. Adding a stage's entire `bin` would also bring its earlier
compiler onto the search path.

The [builder](builder.sh) checks for conflicts when two parents supply
the same path. It keeps the inputs needed by later stages and discards
temporary objects. The [list of Apple utilities](host-tools.nix) is
part of the trust boundary. For example, GCC's configure scripts still
use the host shell and sort.

## Apple silicon

```sh
scripts/audit-stage0.py --system aarch64-darwin expand-response-params
scripts/nix-stage0.sh --native return42 expand-response-params -L
scripts/nix-stage0.sh --native --from-amd64 expand-response-params -L
```

The first build uses the arm64 seed. The last command asks the Intel
seed to assemble the same arm64 listing. It requires Rosetta. The two
routes have distinct fixed-output names so a cached result for one
cannot stand in for the other.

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

## Reading the audit

[The audit](../../scripts/audit-stage0.py) walks build dependencies,
including fetchers and source files absent from the runtime closure.
It checks seed identity, permitted builders, host paths, parent edges
and fixed downloads. It also looks for unexpected binary inputs.
Agreement between successive compilers checks reproducibility. Source
provenance and compiler correctness still require separate review.
