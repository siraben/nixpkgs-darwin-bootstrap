#!/bin/sh
# M0 expands the macros for the first M1 assembler.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin M1-0
m2_compile_core -f "$tools/stringify.c" -f "$tools/M1-macro.c"
m2_assemble M0-darwin
m2_link hex2-darwin
