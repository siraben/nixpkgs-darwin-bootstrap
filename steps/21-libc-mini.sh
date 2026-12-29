#!/bin/sh
# Link and run our first MesCC program with a C library.
set -eu
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
work="$TARGET/work/libc-mini"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

export MACHO_HEADER="$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
export MACHO_PATCHER="$TARGET/bin/macho-patcher"
/bin/sh "$ROOT/scripts/build-libc-mini.sh" "$SOURCES/mescc-libc-fixtures/libc-mini-puts-smoke.c"
/bin/sh "$ROOT/scripts/pad-macho.sh" puts-smoke 41943040
chmod +x puts-smoke
./puts-smoke >puts-smoke.stdout 2>puts-smoke.stderr
test "$(cat puts-smoke.stdout)" = libc-mini
test ! -s puts-smoke.stderr

install -d "$TARGET/share/libc-mini"
cp libc-mini.M1 puts-smoke.M1 "$TARGET/share/libc-mini/"
