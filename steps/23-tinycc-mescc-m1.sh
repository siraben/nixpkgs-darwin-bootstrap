#!/bin/sh
# Translate the compiler to M1. Step 27 links it with the Mes C library.
set -eu
work="$TARGET/work/tinycc-mescc-m1"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

/bin/sh "$ROOT/scripts/mescc-tinycc.sh"
install -d "$TARGET/share/tinycc-mescc-m1"
install -m 644 tcc.M1 "$TARGET/share/tinycc-mescc-m1/"
