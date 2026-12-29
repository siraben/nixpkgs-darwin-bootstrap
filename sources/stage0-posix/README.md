# Building the first C compiler

We keep the files the bootstrap reads here, in the same layout as
[stage0-posix](https://github.com/oriansj/stage0-posix/tree/643598041bf7639883874fe2cdc9d9693c9b03d5).
The three projects advance independently. Compare each directory with
its own upstream revision when updating it.

| Source | Revision |
| --- | --- |
| [M2-Planet](https://github.com/oriansj/M2-Planet) | [b00ce7a8111876a2fa4b20798e98557f5da5f3f9](https://github.com/oriansj/M2-Planet/tree/b00ce7a8111876a2fa4b20798e98557f5da5f3f9) |
| [M2libc](https://github.com/oriansj/M2libc) | [df9ed2cda3935524d821cd24343720a2a2e50f5f](https://github.com/oriansj/M2libc/tree/df9ed2cda3935524d821cd24343720a2a2e50f5f) |
| [mescc-tools](https://github.com/oriansj/mescc-tools) | [76e9d5f35dc965f383f325b5f3352d6154f31e81](https://github.com/oriansj/mescc-tools/tree/76e9d5f35dc965f383f325b5f3352d6154f31e81) |

The Darwin overlays live in [nix/M2libc](../../nix/M2libc). The Intel
tree also carries a Mach-O header with a low data segment. On Apple
Silicon we assemble the upstream instruction definitions together with
the Darwin extensions.

The Apple Silicon target changes four M2-Planet files. `cc.c` selects
`aarch64-darwin` and `cc_globals.{c,h}` carry the selection. In
`cc_emit.c` we leave Apple's reserved x18 alone, use x25 for the stack
and address code and data relative to x28 and x27. This keeps executable
pages read-only when the loader slides the image.

To test a change, build `scripts/nix-stage0.sh --native m2`. The seed
compiler builds M2-Planet, which compiles itself twice. The last two
executables must be byte-identical. The Intel path also has to compile
Mes, where pointer arithmetic and declaration order matter.
