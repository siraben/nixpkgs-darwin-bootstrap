#!/bin/sh
# Link and run our first MesCC program with a C library.
set -eu
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
work="$TARGET/work/libc-mini"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

mkdir -p m1
cp "$SOURCES/mescc-libc-fixtures/libc-mini-puts-smoke.c" puts-smoke.c
set --
for source in mes/__init_io mes/eputs mes/oputs mes/globals stdlib/exit \
    darwin/x86_64-mes-mescc/_exit darwin/x86_64-mes-mescc/_write \
    stdlib/puts string/strlen mes/write; do
    set -- "$@" "$MES_PREFIX/lib/$source.c" "m1/${source##*/}.M1"
done
/bin/sh "$MESCC_OBJECTS" "$@" puts-smoke.c puts-smoke.M1

# Put the client's code before the library's data.
"$M1_SPLIT" --merge m1/*.M1 > libc-mini.M1
"$M1_SPLIT" --merge libc-mini.M1 puts-smoke.M1 > puts-smoke-combined.M1

# This startup calls __init_io, main and exit in that order.
M1 --architecture amd64 --little-endian \
    -f "$MES_PREFIX/lib/m2/x86_64/x86_64_defs.M1" \
    -f "$MES_PREFIX/lib/x86_64-mes/x86_64.M1" \
    -f "$MES_PREFIX/lib/darwin/x86_64-mes-mescc/crt1-libc.M1" \
    -f puts-smoke-combined.M1 -o puts-smoke.hex2
/bin/sh "$ROOT/scripts/link-hex2.sh" hex2 puts-smoke.hex2 puts-smoke

./puts-smoke > puts-smoke.stdout 2> puts-smoke.stderr
test "$(cat puts-smoke.stdout)" = libc-mini
test ! -s puts-smoke.stderr

install -d "$TARGET/share/libc-mini"
cp libc-mini.M1 puts-smoke.M1 "$TARGET/share/libc-mini/"
