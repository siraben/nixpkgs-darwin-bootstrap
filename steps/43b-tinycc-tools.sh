#!/bin/sh
# Use the compiler that just reproduced itself to build every driver
# dependency with the existing fixed-layout linker.
set -eu
work="$TARGET/work/tinycc-tools"
rm -rf "$work"
mkdir -p "$work/check"
cd "$work"
/bin/sh "$ROOT/scripts/build-tinycc-tools.sh" "$TARGET/bin/tcc-boot3" \
    "$SOURCES/tcc-darwin/headers" "$SOURCES/tools" \
    "$SOURCES/bootstrap-c/tinycc-sysv-libc.c" "$ROOT/scripts/link-tinycc-m1.sh"
cd check
/bin/sh "$ROOT/scripts/check-m1-split.sh" "$work/bin/m1-split"
/bin/sh "$ROOT/scripts/check-tinycc-tools.sh" "$work/bin" \
    "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
mv -f "$work/bin/"* "$TARGET/bin/"
