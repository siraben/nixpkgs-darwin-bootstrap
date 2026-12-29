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

set -- "$ROOT/tarballs/gcc-10.5.0.tar.xz" \
    "$ROOT/tarballs/gmp-6.3.0.tar.xz" \
    "$ROOT/tarballs/mpfr-4.2.2.tar.xz" \
    "$ROOT/tarballs/mpc-1.4.1.tar.xz" \
    "$ROOT/tarballs/isl-0.28.1.tar.xz"
for archive; do
    boot_verify_tarball "$archive"
done
/bin/sh "$ROOT/scripts/unpack-gcc.sh" gcc 10.5.0 "$@"

# The bootstrap linker materializes BSS. Limit PCH storage, keep
# the layout assertion and request only installed runtime libraries.
"$TARGET/bin/boot-patch" -p1 -d gcc < "$SOURCES/gcc10-darwin/bootstrap.patch"
# GCC 4.6 needs explicit casts, a constant offsetof and constructor initializers.
"$TARGET/bin/boot-patch" -p1 -d gcc < "$ROOT/nix/patches/gcc-modern/gcc-10.5.0-cxx.patch"
"$TARGET/bin/boot-patch" -p1 -d gcc < "$ROOT/nix/patches/gcc-modern/gcc-10.5.0-static-libgcc.patch"
rm -rf "$out"
mv gcc "$out"
