#!/bin/sh
# Assemble the first concatenator directly. Every later program can
# use catm to combine its header, library and body.
set -eu
tool="$TARGET/bin/catm-darwin"
hex2-darwin "$SOURCES/catm_AMD64_darwin.hex2" "$tool"
/bin/sh "$ROOT/scripts/pad-macho.sh" "$tool" 9437184
chmod +x "$tool"
