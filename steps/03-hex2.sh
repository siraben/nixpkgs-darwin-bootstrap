#!/bin/sh
# hex1 resolves the branches in hex2. Labels can now have names.
set -eu
source="$SOURCES/hex2_AMD64_darwin.hex1"
tool="$TARGET/bin/hex2-darwin"

hex1-darwin "$source" "$tool"
/bin/sh "$ROOT/scripts/pad-macho.sh" "$tool" 25165824
chmod +x "$tool"
cp "$source" "$TARGET/share/"
