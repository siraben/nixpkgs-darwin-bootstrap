#!/bin/sh
# Link MesCC's tcc.M1 with the extended libc from step 26. The M2-built
# splitter places both code sections before the shared data boundary.
set -eu

mes_source="$TARGET/mes-source"
work="$TARGET/work/tinycc-mescc-link"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

m1-split --merge "$TARGET/share/libc-tcc/libc+tcc.M1" \
    "$TARGET/share/tinycc-mescc-m1/tcc.M1" > tcc-combined.M1

# Put Darwin's entry point before the library and compiler.
M1 \
    --architecture amd64 \
    --little-endian \
    -f "$mes_source/lib/m2/x86_64/x86_64_defs.M1" \
    -f "$mes_source/lib/x86_64-mes/x86_64.M1" \
    -f "$mes_source/lib/darwin/x86_64-mes-mescc/crt1-libc.M1" \
    -f tcc-combined.M1 \
    -o tcc.hex2

/bin/sh "$ROOT/scripts/link-hex2.sh" hex2 tcc.hex2 tcc
install tcc "$TARGET/bin/tcc"

## Smoke test
"$TARGET/bin/tcc" -version > tcc-version.stdout 2> tcc-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-version.stdout
test ! -s tcc-version.stderr
"$TARGET/bin/tcc" --version > tcc-long-version.stdout 2> tcc-long-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-long-version.stdout
