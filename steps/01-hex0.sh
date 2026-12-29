#!/bin/sh
# Verify the one executable seed before running it. Assembling its
# source must reproduce every byte, including the Mach-O header.
set -eu
cp "$SEED/hex0-amd64-darwin" "$TARGET/bin/hex0"
/bin/sh "$ROOT/scripts/verify-seed.sh" "$SEED/hex0-amd64-darwin.sha256" "$TARGET/bin/hex0"
chmod +x "$TARGET/bin/hex0"

"$TARGET/bin/hex0" "$SOURCES/hex0-amd64-darwin.hex0" "$TARGET/share/hex0-self"
cmp "$SEED/hex0-amd64-darwin" "$TARGET/share/hex0-self"

cp "$SOURCES/hex0-amd64-darwin.hex0" "$TARGET/share/"
