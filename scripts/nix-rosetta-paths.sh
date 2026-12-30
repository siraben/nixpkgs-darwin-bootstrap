#!/bin/sh
# Rosetta can load the Intel cache from the OS image or its own image.
# dyld looks up the logical name before reading the underlying files.
set -eu
if [ "$(/usr/sbin/sysctl -in hw.optional.arm64)" != 1 ]; then exit 0; fi

paths='/Library/Apple/usr/libexec/oah /usr/libexec/rosetta /private/var/db/oah'
for image in OS Rosetta; do
    cache="Cryptexes/$image/System/Library/dyld"
    if [ -d "/System/$cache" ]; then
        paths="$paths /System/$cache /System/Volumes/Preboot/$cache"
    fi
done
printf '%s\n' "$paths"
