#!/bin/sh
# Compile the small libraries and run puts through the first one.
set -eu
/bin/sh "$ROOT/scripts/build-mescc-libc.sh" libc-mini

# Put the client's code before the library's data.
cd "$TARGET/work/libc-mini"
MES_PREFIX="$TARGET/mes-source"
"$TARGET/bin/m1-split" --merge "$TARGET/share/libc-mini/libc-mini.M1" puts-smoke.M1 > puts-smoke-combined.M1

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
