#!/bin/sh
# TinyCC emits ELF objects. Translate their labels and relocations to M1
# so the assemblers we already have can link TinyCC's own output.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool elf64-to-m1 -f "$SOURCES/tools/elf64-to-m1.c"
