#!/bin/sh
# Verify each archive before extraction. Keep only one copy of the
# compiler and place the prerequisites at GCC's in-tree paths.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"

out="$TARGET/gcc10-source"
work="$TARGET/work/gcc10-source"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
for archive in gcc-10.4.0.tar.xz gmp-6.2.1.tar.xz mpfr-4.2.2.tar.xz \
               mpc-1.3.1.tar.gz isl-0.24.tar.bz2; do
    boot_verify_tarball "$ROOT/tarballs/$archive"
    tar -xf "$ROOT/tarballs/$archive"
done

for dep in gmp-6.2.1 mpfr-4.2.2 mpc-1.3.1 isl-0.24; do
    test -x "$dep/configure"
    mv "$dep" "gcc-10.4.0/${dep%%-*}"
done
test -x gcc-10.4.0/configure
test -s gcc-10.4.0/gcc/gcc.c
# The bootstrap linker materializes BSS. Limit PCH storage, keep
# the layout assertion, and request only installed runtime libraries.
"$TARGET/bin/boot-patch" -p1 -d gcc-10.4.0 < "$SOURCES/gcc10-darwin/bootstrap.patch"
"$TARGET/bin/boot-patch" -p1 -d gcc-10.4.0 < "$ROOT/nix/patches/gcc-modern/gcc-10.4.0-static-libgcc.patch"
rm -rf "$out"
mv gcc-10.4.0 "$out"
