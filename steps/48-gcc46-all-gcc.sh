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
mkdir -p "$out/bin" "$share/work/build"
cd "$share/work"
ln -s "$src_in" src

# shellcheck source=scripts/gcc-elf-tools.sh
. "$ROOT/scripts/gcc-elf-tools.sh"
export TCC_DARWIN_CACHE_DIR="$TARGET/work/gcc46-cache"
/bin/sh "$ROOT/scripts/build-gcc46.sh" "$out" "$headers" "$SOURCES/gcc46-fixtures" "${BOOT_GCC46_JOBS:-1}"
