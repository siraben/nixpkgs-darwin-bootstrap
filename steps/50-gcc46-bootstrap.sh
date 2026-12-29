#!/bin/sh
# Install xgcc, cc1, the merged headers and the runtime. The driver
# checks preprocessing, assembly, separate compilation and 128-bit
# multiplication in its own output directory.
set -eu

out="$TARGET/gcc46-bootstrap"
rm -rf "$out"
mkdir -p "$out"

/bin/bash "$SOURCES/gcc46-scripts/phase37-driver.sh" \
    "$TARGET/gcc46-all-gcc" \
    "$TARGET/gcc46-libgcc" \
    "$TARGET/tcc-darwin-cc-root" \
    "$SOURCES/gcc46-scripts/phase36-bootstrap-as.c" \
    "$TARGET/bin/elf64-to-m1" \
    "$out" \
    4.6.4
