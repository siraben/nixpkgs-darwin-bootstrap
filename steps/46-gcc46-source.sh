#!/bin/sh
# TinyCC can compile both GCC 4.6 front ends as C. The resulting C++
# compiler will build GCC 10. Keep one source tree for the front ends,
# libgcc and libstdc++ so each of them sees the same Darwin changes.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"

work="$TARGET/work/gcc46-source"
out="$TARGET/gcc46-darwin-bootstrap-src"
# Nix links this tree into the current output. Record its stable input
# path so a comparison build can use a different temporary directory.
headers=$(cd "$TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap" && pwd -P)

rm -rf "$work"
mkdir -p "$work"
cd "$work"
set -- "$ROOT/tarballs/gcc-4.6.4.tar.bz2" \
    "$ROOT/tarballs/gmp-4.3.2.tar.bz2" \
    "$ROOT/tarballs/mpfr-2.4.2.tar.bz2" \
    "$ROOT/tarballs/mpc-0.8.1.tar.gz"
for archive; do
    boot_verify_tarball "$archive"
done
/bin/sh "$ROOT/scripts/unpack-gcc.sh" gcc 4.6.4 "$@"
cd gcc

# The generated condition table must compile with TinyCC. The Darwin
# host also reserves 1 GiB for precompiled headers, which the early
# linker would have to write as zero bytes in every compiler.
for patch in gcc46-genconditions-tcc-safe gcc46-darwin-bootstrap-host \
    gcc46-darwin-macho-driver prepare-source; do
    boot-patch -p1 < "$SOURCES/gcc46-patches/$patch.patch"
done

# Point GCC's native include path at the headers used to build it.
{
    printf 'NATIVE_SYSTEM_HEADER_DIR = %s\n' "$headers"
    cat gcc/Makefile.in
} > gcc/Makefile.new
mv gcc/Makefile.new gcc/Makefile.in

cd "$work"
rm -rf "$out"
mv gcc "$out"
