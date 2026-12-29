#!/bin/sh
# M0 expands DEFINE macros into hex2. Its Darwin port already uses
# fixed addresses for its writable storage.
set -eu
mkdir -p "$TARGET/work/m0"
cd "$TARGET/work/m0"

catm-darwin M0-darwin.hex2 \
    "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
    "$SOURCES/M0_AMD64_darwin_body.hex2"
hex2-darwin M0-darwin.hex2 "$TARGET/bin/M0-darwin"
/bin/sh "$ROOT/scripts/pad-macho.sh" "$TARGET/bin/M0-darwin" 41943040
chmod +x "$TARGET/bin/M0-darwin"
