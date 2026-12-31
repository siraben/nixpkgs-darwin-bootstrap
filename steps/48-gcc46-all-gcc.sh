#!/bin/sh
# GCC 4.6 builds both front ends as C. One all-gcc pass supplies the
# C driver, cc1 and cc1plus used by the remaining shell stages.
set -eu
out="$TARGET/gcc46-all-gcc"
src_in="$TARGET/gcc46-darwin-bootstrap-src"
headers=$(cd "$TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap" && pwd -P)
work="$TARGET/work/gcc46-all-gcc"
installed="$out/share/darwin-bootstrap/work"
test -d "$src_in"
rm -rf "$out" "$work"
mkdir -p "$out/bin" "$installed/build/gcc" "$work"
cd "$work"
ln -s "$src_in" src

# shellcheck source=scripts/gcc-elf-tools.sh
. "$ROOT/scripts/gcc-elf-tools.sh"
export TCC_DARWIN_CACHE_DIR="$TARGET/work/gcc46-cache"
/bin/sh "$ROOT/scripts/build-gcc46.sh" "$headers" "$SOURCES/gcc46-fixtures" "${BOOT_GCC46_JOBS:-1}"

# libgcc uses the two drivers, both front ends, the generated headers
# and Make's target flags.
ln -s "$src_in" "$installed/src"
cd build/gcc
mv xgcc g++ cc1 cc1plus libgcc.mvars ./*.h include "$installed/build/gcc/"
ln -s ../share/darwin-bootstrap/work/build/gcc/xgcc "$out/bin/xgcc"

# Keep the inputs to collect-gcc46-provenance.py alongside the programs
# they produced. Leave configure's logs and Makefiles in the work tree.
mv build c-family cp include-fixed ./*.o ./*.a ./*.c ./*.inc insn-conditions.md "$installed/build/gcc/"
