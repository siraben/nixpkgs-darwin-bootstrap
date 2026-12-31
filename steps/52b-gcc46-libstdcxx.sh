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
# shellcheck source=scripts/gcc-elf-tools.sh
. "$ROOT/scripts/gcc-elf-tools.sh"
export CXX="$TARGET/gcc46-cxx/bin/g++"
export CPPFLAGS="-isystem $TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
# TinyCC builds cp-demangle.c for both archives. Its debug records
# would include the absolute paths of the bootstrap headers.
export CFLAGS=-O0 CXXFLAGS=-O0
/bin/sh "$ROOT/scripts/build-gcc46-libstdcxx.sh" "$src" "$TARGET/gcc46-cxx"
cp src/.libs/libstdc++.a libstdc++.a
