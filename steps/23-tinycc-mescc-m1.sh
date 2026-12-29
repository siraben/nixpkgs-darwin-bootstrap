#!/bin/sh
# Use MesCC with ONE_SOURCE=1 to translate TinyCC to M1. The output is
# assembler text. Step 27 links it into the first TinyCC executable.
set -eu

mes_source="$TARGET/mes-source"
nyacc_dir="$TARGET/nyacc/share/nyacc-1.09.1"
tinycc_src="$TARGET/tinycc-mes-src"
work="$TARGET/work/tinycc-mescc-m1"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

M1="$TARGET/bin/M1" HEX2="$TARGET/bin/hex2" \
    /bin/sh "$ROOT/scripts/mescc-tinycc.sh" "$mes_source" "$nyacc_dir" "$tinycc_src" \
        "$TARGET/bin/mes-m2" "$TARGET/share/mescc-trivial/mescc.scm" "$TARGET/bin/m1-split"
install -d "$TARGET/share/tinycc-mescc-m1"
cp tcc.M1 tcc-mescc.stdout tcc-mescc.stderr "$TARGET/share/tinycc-mescc-m1/"
