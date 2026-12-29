#!/bin/sh
# Apply our source patches before the first TinyCC is available.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool boot-patch -f "$SOURCES/tools/boot-patch.c"
mkdir -p "$TARGET/work/boot-patch/smoke"
cd "$TARGET/work/boot-patch/smoke"
/bin/sh "$ROOT/scripts/check-boot-patch.sh" "$TARGET/bin/boot-patch"
