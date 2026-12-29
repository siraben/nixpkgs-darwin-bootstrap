#!/bin/sh
# The patcher needs no writable data of its own, so it can use the
# single-segment template. Its __LINKEDIT starts at 16 MiB.
set -eu
mkdir -p "$TARGET/work/macho-patcher"
cd "$TARGET/work/macho-patcher"

catm-darwin combined.M1 "$SOURCES/amd64_defs.M1" "$SOURCES/macho-patcher.M1"
M0-darwin combined.M1 body.hex2
catm-darwin image.hex2 "$SOURCES/MACHO-amd64.hex2" body.hex2
hex2-darwin image.hex2 macho-patcher
/bin/sh "$ROOT/scripts/pad-macho.sh" macho-patcher 16777216
install -m 755 macho-patcher "$TARGET/bin/macho-patcher"
