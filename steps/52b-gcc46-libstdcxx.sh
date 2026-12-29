#!/bin/sh
# Build the static C++ runtime required by the GCC 10 build compiler.
set -eu

src="$TARGET/gcc46-darwin-bootstrap-src/libstdc++-v3"
test -x "$src/configure"                || { echo "52b: missing $src/configure" >&2; exit 1; }
test -x "$TARGET/gcc46-cxx/bin/g++"      || { echo "52b: missing g++ wrapper (run step 52)" >&2; exit 1; }
test -x "$TARGET/bin/tcc-darwin-cc"      || { echo "52b: missing tcc-darwin-cc" >&2; exit 1; }

work="$TARGET/work/libstdcxx46"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

export PATH="$TARGET/bin:/usr/bin:/bin"
export MACOSX_DEPLOYMENT_TARGET=10.6
export CC="$TARGET/bin/tcc-darwin-cc"
export CXX="$TARGET/gcc46-cxx/bin/g++"
export CPPFLAGS="-isystem $TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
export CXXFLAGS="-g"
export AR="$TARGET/bin/boot-ar"
export RANLIB="$ROOT/scripts/boot-ranlib"
export NM=/usr/bin/nm

echo "== configuring gcc-4.6 libstdc++-v3 (slow: C++ conftests) =="
"$src/configure" \
  --host=x86_64-apple-darwin --build=x86_64-apple-darwin \
  --disable-shared --disable-libstdcxx-pch --disable-multilib \
  --enable-threads=single --enable-cstdio=stdio \
  MAKEINFO=true

"$TARGET/bin/make" all -j1 MAKEINFO=true \
  AR="$AR" RANLIB="$RANLIB" NM="$NM"

test -s include/x86_64-apple-darwin/bits/c++config.h
test -s libsupc++/.libs/libsupc++.a
cp src/.libs/libstdc++.a libstdc++.a
"$AR" t libstdc++.a > libstdc++.members
test -s libstdc++.members
