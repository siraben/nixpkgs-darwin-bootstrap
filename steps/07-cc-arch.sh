#!/bin/sh
# Build the first C subset compiler, then check its file interface and
# relocated data. Step 08 feeds its M1 output to M0 to build M2-Planet.
set -eu

work="$TARGET/work/cc-arch"; mkdir -p "$work"; cd "$work"
## macho-patcher reads the body source (without the header template)
## to locate the first data label, so keep a local copy of the body.
cp "$SOURCES/cc_arch-0-darwin.hex2" cc_arch-0.hex2
catm-darwin cc_arch.hex2 "$SOURCES/MACHO-amd64-lowdata.hex2" cc_arch-0.hex2
hex2-darwin cc_arch.hex2 "$TARGET/bin/cc_arch-darwin"
macho-patcher m2-segments cc_arch-0.hex2 "$TARGET/bin/cc_arch-darwin"
## Pad to the 0x2800000 __LINKEDIT file offset (see step 05).
/bin/sh "$ROOT/scripts/pad-macho.sh" "$TARGET/bin/cc_arch-darwin" 41943040
chmod +x "$TARGET/bin/cc_arch-darwin"

/bin/sh "$ROOT/scripts/check-cc-arch.sh" "$TARGET/bin/cc_arch-darwin"
