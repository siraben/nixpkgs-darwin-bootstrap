#!/bin/sh
# Configure the C front end of GCC 10. TinyCC builds the C support code,
# GCC 4.6 builds the compiler in C++, and both use the bootstrap headers.
# Skip the static analyzer and Graphite. Building C needs no ISL.
# Step 55 builds the compiler. Step 57 uses it to build core libgcc.
set -eu

. "$ROOT/scripts/gcc10-env.sh"

test -x "$GCC10_SRC/configure" || {
    echo "54: missing $GCC10_SRC/configure (run step 53)" >&2; exit 1
}

rm -rf "$GCC10_BUILD"
mkdir -p "$GCC10_BUILD"
cd "$GCC10_BUILD"

# GCC saves this command in the driver and uses source names in its
# diagnostics. Keep both relative to the build. GCC relocates a sysroot
# under its configured prefix when it finds the directory beside gcc/.
prefix=/darwin-bootstrap
ln -s "$GCC10_SRC" src
mkdir sysroot
ln -s "$GCC10_SYS" sysroot/include
./src/configure \
    --prefix="$prefix" \
    --build=x86_64-apple-darwin --host=x86_64-apple-darwin --target=x86_64-apple-darwin \
    --with-native-system-header-dir=/include \
    --with-sysroot="$prefix/sysroot" \
    --disable-bootstrap --disable-shared --disable-multilib --disable-nls \
    --disable-plugin --disable-lto --disable-analyzer \
    --disable-libsanitizer --disable-libssp --disable-libquadmath --disable-libgomp \
    --disable-dependency-tracking --without-isl \
    --enable-languages=c \
    MAKEINFO=true

test -f "$GCC10_BUILD/Makefile" || {
    echo "54: configure produced no top Makefile" >&2; exit 1
}
echo "gcc10 configured at $GCC10_BUILD (all-gcc, languages=c)"
