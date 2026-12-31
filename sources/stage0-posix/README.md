# Building the first C compiler

We keep the files the bootstrap reads here, in the same layout as
[stage0-posix](https://github.com/oriansj/stage0-posix/tree/643598041bf7639883874fe2cdc9d9693c9b03d5).
The ports and the compiler projects advance independently. Compare each directory with
its own upstream revision when updating it.

| Source | Revision |
| --- | --- |
| [stage0-posix-amd64](https://github.com/oriansj/stage0-posix-amd64) | [15535f88e25825f01a0de275b6d45f77e618bd6b](https://github.com/oriansj/stage0-posix-amd64/tree/15535f88e25825f01a0de275b6d45f77e618bd6b) |
| [stage0-posix-aarch64](https://github.com/oriansj/stage0-posix-aarch64) | [9015b9e048bd969ffc7884399a17952f21d7a039](https://github.com/oriansj/stage0-posix-aarch64/tree/9015b9e048bd969ffc7884399a17952f21d7a039) |
| [M2-Planet](https://github.com/oriansj/M2-Planet) | [b00ce7a8111876a2fa4b20798e98557f5da5f3f9](https://github.com/oriansj/M2-Planet/tree/b00ce7a8111876a2fa4b20798e98557f5da5f3f9) |
| [M2libc](https://github.com/oriansj/M2libc) | [df9ed2cda3935524d821cd24343720a2a2e50f5f](https://github.com/oriansj/M2libc/tree/df9ed2cda3935524d821cd24343720a2a2e50f5f) |
| [mescc-tools](https://github.com/oriansj/mescc-tools) | [76e9d5f35dc965f383f325b5f3352d6154f31e81](https://github.com/oriansj/mescc-tools/tree/76e9d5f35dc965f383f325b5f3352d6154f31e81) |

## Checking the ports

There is no patch command when hex0 starts. The first pass reads
the Darwin listings directly. By [step 16](../../steps/16-m2-planet.sh)
the Intel chain has built both a patcher and a SHA-256 reader.
It can now [replay the ports](../../scripts/replay-ports.sh) offline.

1. Copy the ported files to a work directory. Undo the
   [patches](../../nix/patches/stage0) for both architectures.
2. Hash the recovered files. Each row in [sources.txt](../../nix/patches/stage0/sources.txt)
   gives the SHA-256 of the upstream file, its project and path, and
   the location of the port in this tree.
3. Apply the patches again and compare every byte with the first pass.
   Rebuild M2-Planet with the resulting sources and the full runtime.

To review a change independently, start with the Git revision in the
patch header. From a clean checkout of that project, `git apply -p2`
strips the project name as well as the usual `a/` and `b/` prefixes.
The [standalone Arm build](../../nix/stage0/aarch64) reads its own
listings and does not need the Intel patcher.

## From hex1 to the first C compiler

We maintain [hex1 and hex2](../../nix/hex0/sources) in the languages
their predecessors can read. Keep hex1's branch offsets relative to
the byte after the instruction. In hex2, each one-character label
corresponds to the longer name in its comment. Both programs receive
argv in rsi and test the carry flag after Darwin system calls.

M0 expands the [first C compiler](../../nix/M2libc/amd64/cc_amd64_darwin.M1)
directly. Compare it with `cc_amd64.M1` at the AMD64 revision above.
The port changes the entry point, file operations, heap and string checks.
It marks the writable type table with `:ELF_data`. Keep the literal tab
and newline in `weird_string_0` when editing the source.

The Darwin overlays live in [nix/M2libc](../../nix/M2libc). The Intel
tree also carries a Mach-O header with a low data segment. The full
runtime compiles M2libc's stdlib.c and string.c together. We keep
the definition of memset in string.c and declare it before calloc
in stdlib.c. Each architecture supplies exit in `libc-core-Darwin.M1`.

## Apple silicon

Assemble the upstream instruction definitions together with the
Darwin extensions.

The [Arm port](../../nix/patches/stage0/M2-Planet.patch) changes
four M2-Planet files. `cc.c` selects
`aarch64-darwin` and `cc_globals.{c,h}` carry the selection. In
`cc_emit.c` we leave Apple's reserved x18 alone, use x25 for the stack
and address code and data relative to x28 and x27. This keeps executable
pages read-only when the loader slides the image.

To test a change, build `scripts/nix-stage0.sh --native m2`. The seed
compiler builds M2-Planet, which compiles itself twice. The last two
executables must be byte-identical. The Intel path also has to compile
Mes, where pointer arithmetic and declaration order matter.

## Writing tools for M2-Planet

Use ordinary array indexing, pointer arithmetic, conditional expressions
and prefix or postfix updates. Pointer subtraction counts elements.
Cast both operands to byte pointers when you need a distance in bytes.
An `extern` declaration reserves no storage. Give each shared object one
definition, as in the [Mes port](../mes-darwin).

Three differences matter when reading the early tools.

* Logical operators evaluate both operands and use bitwise instructions.
  Test a pointer first, then inspect its contents in the body of the test.
  The [ELF converter](../../nix/bootstrap/elf64-to-m1.c) uses this rule
  when finishing a data fragment.
* On AMD64 an M2 integer occupies a machine word. Read object-file fields
  at their on-disk widths. TinyCC will use a 32-bit `int` later.
* The constant-expression parser accepts fewer expressions than the
  runtime parser. In TinyCC's `elf.h` the array bound `EI_NIDENT` expands to
  `(16)`. Removing those parentheses still leaves `LDOUBLE_SIZE/4` in `tcc.h`.
  This is one reason we compile TinyCC with Mes.

The [patcher](../tools/boot-patch.c) is a short example of this dialect.
It uses a structure for each hunk and indexes arrays of line pointers.
