# shellcheck shell=sh
# Both compiler drivers assemble and link through TinyCC. These builds
# make ELF objects and static archives. Keep Autoconf from discovering
# Apple's Mach-O tools on PATH, even on a machine with Xcode installed.
export CC="$TARGET/bin/tcc-darwin-cc"
export MAKE="$TARGET/bin/make"
export AR="$TARGET/bin/boot-ar" RANLIB="$ROOT/scripts/boot-ranlib"
export AS=false LD=false NM=false STRIP=false
export DSYMUTIL=false LIPO=false OTOOL=false
