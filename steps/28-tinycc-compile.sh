#!/bin/sh
# This TinyCC produces ELF objects. Step 31 will translate them to Mach-O.
set -eu
work="$TARGET/work/tinycc-compile"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
exec /bin/sh "$ROOT/scripts/check-tinycc.sh" tcc
