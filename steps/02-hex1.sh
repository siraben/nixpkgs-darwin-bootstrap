#!/bin/sh
# hex0 decodes pairs of digits. hex1 adds one-character labels.
set -eu
source="$SOURCES/hex1_AMD64_darwin.hex0"
tool="$TARGET/bin/hex1-darwin"

hex0 "$source" "$tool"
/bin/sh "$ROOT/scripts/pad-macho.sh" "$tool" 16777216
chmod +x "$tool"
cp "$source" "$TARGET/share/"
