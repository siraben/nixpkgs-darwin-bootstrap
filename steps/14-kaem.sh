#!/bin/sh
# Exercise the finished toolchain on kaem, the bootstrap command interpreter.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

kaem="$SOURCES/stage0-posix/mescc-tools/Kaem"
build_m2_tool kaem \
    -f "$kaem/kaem.h" \
    -f "$kaem/variable.c" \
    -f "$kaem/kaem_globals.c" \
    -f "$kaem/kaem.c"
cd "$TARGET/work/kaem"
/bin/sh "$ROOT/scripts/check-kaem.sh" "$TARGET/bin/kaem"
