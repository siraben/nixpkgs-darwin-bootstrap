#!/bin/sh
set -eu
/bin/sh "$ROOT/scripts/rebuild-tinycc-tool.sh" synth-inject

# Recheck after all fixed-layout helpers have been replaced.
mkdir -p "$TARGET/work/hosted-synth-inject/check"
cd "$TARGET/work/hosted-synth-inject/check"
/bin/sh "$ROOT/scripts/check-m1-split.sh" "$TARGET/bin/m1-split"
/bin/sh "$ROOT/scripts/check-tinycc-tools.sh" "$TARGET/bin" \
    "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
mkdir driver
cd driver
/bin/sh "$ROOT/scripts/check-tinycc-driver.sh" "$TARGET/bin/tcc-darwin-cc" "$TARGET/bin/boot-ar" \
    "$SOURCES/tcc-darwin/selftest"
