#!/bin/sh
# Build the runtime with the previous step's cc1, the TinyCC assembler
# and linker, and the bootstrap archive tools.
set -eu
out="$TARGET/gcc46-libgcc"
work="$TARGET/work/gcc46-libgcc"
rm -rf "$out" "$work"
mkdir -p "$work"
cd "$work"
export MAKE="$TARGET/bin/make" NM=/usr/bin/nm
export RANLIB="$ROOT/scripts/boot-ranlib"
/bin/bash "$SOURCES/gcc46-scripts/phase36-libgcc.sh" \
    "$TARGET/gcc46-all-gcc" \
    "$TARGET/tcc-darwin-cc-root" \
    "$SOURCES/gcc46-scripts/phase36-bootstrap-as.c" \
    "$SOURCES/gcc46-scripts/phase36-xgcc-wrapper.sh" \
    "$out" 4.6.4
