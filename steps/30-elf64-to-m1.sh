#!/bin/sh
# TinyCC emits ELF objects. Translate their labels and relocations to M1
# so the assemblers we already have can link TinyCC's own output.
set -eu
/bin/sh "$ROOT/scripts/build-m2-tool.sh" elf64-to-m1 "$SOURCES/tools/elf64-to-m1.c"
