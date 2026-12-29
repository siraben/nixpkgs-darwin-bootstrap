#!/bin/sh
# Start from release archives. GCC finds the four arithmetic libraries
# beside its own sources and builds them with the preceding compiler.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"
out="$TARGET/gcc10-source"
work="$TARGET/work/gcc10-source"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

unpack() {
    archive="$ROOT/tarballs/$2"
    boot_verify_tarball "$archive"
    mkdir -p "$1"
    tar -xf "$archive" --strip-components=1 -C "$1"
    test -x "$1/configure"
}
unpack gcc gcc-10.5.0.tar.xz
unpack gcc/gmp gmp-6.3.0.tar.xz
unpack gcc/mpfr mpfr-4.2.2.tar.xz
unpack gcc/mpc mpc-1.4.1.tar.xz
unpack gcc/isl isl-0.28.1.tar.xz
test "$(cat gcc/gcc/BASE-VER)" = 10.5.0

# The bootstrap linker materializes BSS. Limit PCH storage, keep
# the layout assertion and request only installed runtime libraries.
"$TARGET/bin/boot-patch" -p1 -d gcc <"$SOURCES/gcc10-darwin/bootstrap.patch"
"$TARGET/bin/boot-patch" -p1 -d gcc <"$ROOT/nix/patches/gcc-modern/gcc-10.5.0-static-libgcc.patch"
rm -rf "$out"
mv gcc "$out"
