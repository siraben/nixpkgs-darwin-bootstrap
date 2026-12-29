# Building before stdenv

Import `nix/stage0` directly. Its inputs are one seed and its listing,
the selected source files and scripts, and fixed-output source downloads.
It uses Nix builtins and ordinary derivations, with no flake input or
Nixpkgs import. Evaluate the graph separately from the packaged tools in
`nix/packages.nix`.

From the repository root on Darwin, with the Nix command interface enabled,
run the following commands. The wrapper sets the sandbox and host permissions
only for this invocation. The Python audit runs outside the build.

```sh
python3 scripts/audit-stage0.py
scripts/nix-stage0.sh tools mes -L
scripts/nix-stage0.sh tools mes --rebuild -L
scripts/nix-stage0.sh make libc --max-jobs 2 -L
```

The default system is `x86_64-darwin`. Apple silicon requires Rosetta and
Nix support for that system. After the Intel seed the Darwin shell drives
the same recipes as `build.sh`.

## Native Apple silicon

```sh
python3 scripts/audit-stage0.py --system aarch64-darwin
scripts/nix-stage0.sh --argstr system aarch64-darwin raw hex1 hex2 m0 -L
```

Here the seed reassembles itself and the resulting hex0 builds hex1.
Hex1 resolves single-character branch labels to assemble hex2, which
resolves named labels to build M0.
Each builder accepts an input listing and an output filename. The listings
describe little-endian arm64 instructions, including branch displacements.
The common Mach-O header and ad-hoc signature are text as well. Nix supplies
the zeros through the 16 KiB page boundary. Darwin checks the embedded
page digest on execution. This checks integrity, not the source's behavior.

## Intel stages

| Output | Recipes | Input |
| --- | --- | --- |
| `raw` | Self-assemble and check the pinned output | Selected executable and byte listing |
| `tools` | 02 through 14c | `raw` |
| `mes` | 15 through 20 | `tools`, Mes and Nyacc |
| `libc` | 21, 24 and 25 | `mes` |
| `libc-tcc` | 26 | `mes` |
| `tinycc-m1` | 22 and 23 | `mes`, vendored TinyCC |
| `tinycc` | 27 through 43 | `libc-tcc` and `tinycc-m1` |
| `cc` | 43b through 44g | `tinycc` |
| `make` | 45 | `cc` and GNU Make |

The regular libc build is a separate check. TinyCC uses the extended
variant. Each stage links back to its prerequisites, so its output keeps
the earlier tools available. The graph audit checks **build** dependencies,
including fetchers and sources that disappear from runtime closures. Its
file scan catches binary blobs containing NUL bytes. It cannot establish
source provenance or prove that a program implements its specification.

The kernel, Nix, dyld, system libraries, translation on Apple silicon,
shell and listed Apple file utilities remain trusted. See
[host-tools.nix](host-tools.nix) and the [launcher](../../scripts/nix-stage0.sh)
for the exact permissions. Review changes to both. This is an experiment
in replacing the initial tool bundle. It does not provide the native
arm64 compiler, system SDK and complete tool set needed by Darwin stdenv.
