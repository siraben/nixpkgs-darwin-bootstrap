#!/bin/sh
# Rebuild M1 with the full runtime and the new multi-file linker.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin M1
m2_compile -f "$tools/stringify.c" -f "$tools/M1-macro.c"
m2_assemble M1-0
m2_link hex2-1
