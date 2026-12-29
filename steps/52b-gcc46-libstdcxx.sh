#!/bin/sh
# Build the static C++ runtime required by the GCC 10 build compiler.
set -eu

src="$TARGET/gcc46-darwin-bootstrap-src/libstdc++-v3"
work="$TARGET/work/libstdcxx46"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

export PATH="$TARGET/bin:/usr/bin:/bin"
export MACOSX_DEPLOYMENT_TARGET=10.6
export CC="$TARGET/bin/tcc-darwin-cc"
# Libtool probes the assembler and linker even for a static archive.
# Both compiler drivers use TinyCC for these two jobs.
export AS="$TARGET/bin/tcc" LD="$TARGET/bin/tcc"
export CXX="$TARGET/gcc46-cxx/bin/g++"
export CPPFLAGS="-isystem $TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
export CXXFLAGS="-g"
export AR="$TARGET/bin/boot-ar"
export RANLIB="$ROOT/scripts/boot-ranlib"
export NM=/usr/bin/nm

export MAKE="$TARGET/bin/make"
/bin/sh "$ROOT/scripts/build-gcc46-libstdcxx.sh" "$src" "$TARGET/gcc46-cxx"
cp src/.libs/libstdc++.a libstdc++.a
