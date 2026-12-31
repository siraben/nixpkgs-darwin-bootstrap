#!/bin/sh
# The first compiler and patcher need readable Darwin sources before
# either can run. Once they exist, check both sides of every early port.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"
tree=$SOURCES/..
patches=$tree/nix/patches/stage0
work=$TARGET/work/ports/stage0-posix
rm -rf "$work"
mkdir -p "$work"
cd "$work"

# Keep unchanged files beside the ones we reconstruct for M2-Planet.
cp -RL "$SOURCES/stage0-posix/M2-Planet" "$SOURCES/stage0-posix/M2libc" .
chmod -R u+w M2-Planet M2libc
while read -r hash upstream port; do
    mkdir -p "${upstream%/*}"
    cat "$tree/$port" > "$upstream"
done < "$patches/sources.txt"

# Undo the ports. A patch paired with the wrong upstream revision must
# fail here even if applying it again would reproduce the checkout.
for patch in "$patches"/*.patch; do
    boot-patch -s -R -p1 "$patch"
done
while read -r hash upstream port; do
    boot_check_digest "$upstream" "$hash" "$TARGET/bin/boot-sha256"
done < "$patches/sources.txt"

for patch in "$patches"/*.patch; do
    boot-patch -s -p1 "$patch"
done
while read -r hash upstream port; do
    cmp "$upstream" "$tree/$port"
done < "$patches/sources.txt"

# The full runtime uses this name alongside the core runtime.
mv M2libc/amd64/libc-full.M1 M2libc/amd64/libc-full-Darwin.M1
