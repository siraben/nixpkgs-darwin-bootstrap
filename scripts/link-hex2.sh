#!/bin/sh
# Link a flat amd64 body into the lowdata Mach-O template. The linker
# needs the header. The relocator counts bytes in the body alone.
set -eu
linker=$1
body=$2
image=$3
header="$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"

if [ "$linker" = hex2-darwin ]; then
    # The first linker takes one input and knows the base address.
    catm-darwin combined.hex2 "$header" "$body"
    hex2-darwin combined.hex2 "$image"
else
    "$linker" --architecture amd64 --little-endian --base-address 0x600000 \
        -f "$header" -f "$body" -o "$image"
fi

# __DATA starts at 8 MiB and occupies 32 MiB. Reserve the full file
# range up to __LINKEDIT before signing.
macho-patcher m2-segments "$body" "$image"
/bin/sh "$ROOT/scripts/pad-macho.sh" "$image" 41943040
chmod +x "$image"
