#!/bin/sh
# cc_arch is the first C compiler. It is the first program whose
# writable data we can place using the new relocator.
set -eu
mkdir -p "$TARGET/work/cc-arch"
cd "$TARGET/work/cc-arch"

/bin/sh "$ROOT/scripts/link-hex2.sh" hex2-darwin \
    "$SOURCES/cc_arch-0-darwin.hex2" "$TARGET/bin/cc_arch-darwin"
/bin/sh "$ROOT/scripts/check-cc-arch.sh" "$TARGET/bin/cc_arch-darwin"
