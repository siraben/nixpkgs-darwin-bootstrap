#!/bin/sh
# Build the static C++ runtime in a fresh directory. CC, CXX and the
# archive tools must agree on one object format for the entire build.
set -eu
src=$1
prefix=$2
target=x86_64-apple-darwin
jobs=${BOOT_GCC46_JOBS:-1}
case "$jobs" in
    '' | 0 | *[!0-9]*)
        echo "invalid C++ build parallelism: $jobs" >&2
        exit 2
        ;;
esac

# libstdc++ reads the thread model from the actual compiler, even with
# --enable-threads=single. A stale POSIX configuration needs pthread.h.
$CXX -v > compiler.log 2>&1
grep -Fxq 'Thread model: single' compiler.log || {
    cat compiler.log >&2
    exit 1
}

"$src/configure" \
    --prefix="$prefix" --build="$target" --host="$target" --target="$target" \
    --disable-shared --disable-multilib --disable-nls --disable-libstdcxx-pch \
    --enable-threads=single --enable-cstdio=stdio MAKEINFO=true

"$MAKE" -j"$jobs" all MAKEINFO=true AR="$AR" RANLIB="$RANLIB" NM="$NM"
test -s "include/$target/bits/c++config.h"
test -s libsupc++/.libs/libsupc++.a
test -s src/.libs/libstdc++.a
"$AR" t src/.libs/libstdc++.a > libstdc++.members
grep -q '[.]o$' libstdc++.members
