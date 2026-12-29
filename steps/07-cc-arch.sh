#!/bin/sh
# Expand the first C compiler with M0. The :ELF_data label separates
# its read-only strings from the type table it updates at startup.
set -eu
mkdir -p "$TARGET/work/cc-arch"
cd "$TARGET/work/cc-arch"

M0-darwin "$SOURCES/cc_amd64_darwin.M1" cc.hex2
/bin/sh "$ROOT/scripts/link-hex2.sh" hex2-darwin cc.hex2 "$TARGET/bin/cc_arch-darwin"
/bin/sh "$ROOT/scripts/check-cc-arch.sh" "$TARGET/bin/cc_arch-darwin"
