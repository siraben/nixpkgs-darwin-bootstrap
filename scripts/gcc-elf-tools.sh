# shellcheck shell=sh
# Both compiler drivers assemble and link through TinyCC. These builds
# make ELF objects and static archives. Keep Autoconf from discovering
# Apple's Mach-O tools on PATH, even on a machine with Xcode installed.
# GCC includes the link command in its precompiled header checksum.
# The caller puts $TARGET/bin first. Use the driver's name so a Nix
# rebuild hashes the same command in a different output directory.
export CC=tcc-darwin-cc
export MAKE="$TARGET/bin/make"
export AR="$TARGET/bin/boot-ar" RANLIB="$ROOT/scripts/boot-ranlib"
# GCC's plugin check calls nm directly. Disable that unused feature
# at configure time too, before the test can bypass these settings.
export AS=false LD=false NM=false STRIP=false
export DSYMUTIL=false LIPO=false OTOOL=false
export NMEDIT=false INSTALL_NAME_TOOL=false
export AS_FOR_TARGET="$AS" LD_FOR_TARGET="$LD" NM_FOR_TARGET="$NM"
export AR_FOR_TARGET="$AR" RANLIB_FOR_TARGET="$RANLIB"
