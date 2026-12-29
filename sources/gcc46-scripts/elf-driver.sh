#!/bin/bash
# Let GCC parse options and arrange each compile, assembly and link.
# The -B directory from the runtime build supplies TinyCC's as and ld.
set -eo pipefail
root=$(cd -P "${0%/*}/../.." && pwd)
version=4.6.4
target=x86_64-apple-darwin
tools="$root/gcc46-libgcc/libexec/gcc/$target/$version"
runtime="$root/gcc46-libgcc/lib/gcc/$target/$version"
headers="$root/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
export MACOSX_DEPLOYMENT_TARGET=10.6
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH

driver="$tools/xgcc"
args=(-B"$tools/" -nostdinc -pipe -mno-sse3
    -fno-asynchronous-unwind-tables -fno-unwind-tables)
libs=(-L"$runtime" -lgcc)
if [ "${0##*/}" = g++ ]; then
    driver="$tools/g++"
    cxx="$root/work/libstdcxx46"
    args+=(-D__BOOT_PLAIN_STAT__ -I"$cxx/include" -I"$cxx/include/$target"
        -I"$root/gcc46-darwin-bootstrap-src/libstdc++-v3/libsupc++")
    # The C++ library is itself built by this driver.
    if [ -f "$cxx/libstdc++.a" ]; then
        libs+=(-L"$cxx" -lstdc++ -L"$cxx/libsupc++/.libs" -lsupc++)
    fi
fi
args+=(-isystem "$headers")
if [ "$#" = 1 ] && [ "$1" = -v ]; then
    exec "$driver" -v
fi
for arg in "$@"; do
    case "$arg" in
        -E | -M | -MM | -c | -S | -fsyntax-only | -nostdlib | -nodefaultlibs | --version | --help | -dump* | -print-* | -###)
            exec "$driver" "${args[@]}" "$@"
            ;;
    esac
done
exec "$driver" "${args[@]}" -nostartfiles -nodefaultlibs "$@" "${libs[@]}"
