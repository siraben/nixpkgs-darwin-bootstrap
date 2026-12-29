#!/bin/sh
# Rebuild the early M2-Planet splitter with TinyCC for the GCC links.
# Stage the replacement separately because linking it uses the current copy.
set -eu
work="$TARGET/work/m1-split-tcc"
mkdir -p "$work"
cd "$work"
"$TARGET/bin/tcc-darwin-cc" "$SOURCES/tools/m1-split.c" -o m1-split
/bin/sh "$ROOT/scripts/check-m1-split.sh" "$PWD/m1-split"
install m1-split "$TARGET/bin/m1-split"
