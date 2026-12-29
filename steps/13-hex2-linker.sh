#!/bin/sh
# Assemble hex2 with the new M1 and let the first hex2 link its successor.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin hex2
m2_compile_hex2
m2_assemble M1
m2_link hex2-1

# Compare the unsigned images. Both assembler/linker pairs must agree.
cmp "$TARGET/work/hex2-1/hex2-1" hex2
