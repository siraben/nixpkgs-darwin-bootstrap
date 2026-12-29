#!/bin/sh
# Build the optional debug-footer writer with the same core runtime as M1.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin blood-macho-0
m2_compile_core -f "$tools/stringify.c" -f "$tools/blood-elf.c"
m2_assemble M0-darwin
m2_link hex2-darwin
