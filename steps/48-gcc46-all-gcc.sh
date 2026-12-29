#!/bin/sh
# GCC 4.6 builds both front ends as C. One all-gcc pass supplies the
# C driver, cc1 and cc1plus used by the remaining shell stages.
set -eu
out="$TARGET/gcc46-all-gcc"
src_in="$TARGET/gcc46-darwin-bootstrap-src"
headers="$TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
share="$out/share/darwin-bootstrap"
test -d "$src_in"
rm -rf "$out"
mkdir -p "$out/bin" "$share/work/src" "$share/work/build"
cd "$share/work"
cp -R "$src_in/." src/
chmod -R u+w src
BOOT_PATCH="$TARGET/bin/boot-patch" \
    PREPARE_SOURCE_PATCH="$SOURCES/gcc46-patches/prepare-source.patch" \
    /bin/sh "$SOURCES/gcc46-scripts/phase35-prepare-source.sh" "$headers"

export CC="$TARGET/bin/tcc-darwin-cc" MAKE="$TARGET/bin/make"
export AR="$TARGET/bin/boot-ar" RANLIB="$ROOT/scripts/boot-ranlib"
export NM=/usr/bin/nm STRIP=/usr/bin/strip LIPO=/usr/bin/lipo OTOOL=/usr/bin/otool
export TCC_DARWIN_CACHE_DIR="$TARGET/work/gcc46-cache"
/bin/sh "$ROOT/scripts/build-gcc46.sh" "$out" "$headers" "$SOURCES/gcc46-fixtures" "${BOOT_GCC46_JOBS:-1}"
