#!/bin/sh
# Extend an unsigned Mach-O to its declared __LINKEDIT offset. Writing the
# last byte unconditionally would silently overwrite a full image.
set -eu
image=$1
size=$2
case "$size" in '' | *[!0-9]*) exit 2 ;; esac
test -s "$image"
current=$(wc -c < "$image")
if [ "$current" -gt "$size" ]; then
    echo "$image exceeds its $size-byte Mach-O layout" >&2
    exit 1
fi
if [ "$current" -lt "$size" ]; then
    dd if=/dev/zero of="$image" bs=1 count=1 seek=$((size - 1)) conv=notrunc status=none
fi
test "$(wc -c < "$image")" -eq "$size"
