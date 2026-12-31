# shellcheck shell=sh
# Shared host and build tools for GCC 10. The libgcc recipe selects
# Darwin binary tools separately for the target archive.
ROOT="${ROOT:?gcc10-env.sh: ROOT must be set}"
TARGET="${TARGET:-$ROOT/target}"

unset SDKROOT COMPILER_PATH GCC_EXEC_PREFIX LIBRARY_PATH
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH
export TARGET
# GCC hashes the link command. Use the C++ driver's name just as we do
# for TinyCC, after checking that it resolves inside the bootstrap.
test -x "$TARGET/gcc46-cxx/bin/g++" || {
    echo "missing bootstrap g++ (run step 52)" >&2
    exit 1
}
export PATH="$TARGET/gcc46-cxx/bin:$TARGET/bin:/usr/bin:/bin"
# shellcheck source=scripts/gcc-elf-tools.sh
. "$ROOT/scripts/gcc-elf-tools.sh"
GCC10_SRC="$TARGET/gcc10-source"
GCC10_BUILD="$TARGET/work/gcc10-all-gcc/build"
GCC10_SYS="$TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
export GCC10_SRC GCC10_BUILD GCC10_SYS

export LC_ALL=C
export MACOSX_DEPLOYMENT_TARGET=10.6
export CONFIG_SITE="$ROOT/sources/gcc10-darwin/config.site"
# Do not share resolved archive members between builds.
export TCC_DARWIN_CACHE_DIR="${TCC_DARWIN_CACHE_DIR:-$TARGET/work/.tcc-darwin-archive-cache}"

export CXX=g++
export CPP="$ROOT/scripts/tcc-cpp"
export CXXCPP="$ROOT/scripts/gxx-cpp"
export CC_FOR_BUILD="$CC"
export CXX_FOR_BUILD="$CXX"

# Generated files such as insn-emit.c keep over a gigabyte live. GCC 4.6
# otherwise starts collecting at a few megabytes and rescans the heap.
GCC10_GGC="--param ggc-min-heapsize=1048576 --param ggc-min-expand=400"
export GCC10_GGC
export CXXFLAGS="-O0 -std=gnu++0x -mno-sse3 $GCC10_GGC"
export CFLAGS="-O0 $GCC10_GGC"

export BOOT_AR="$AR"
export AR_FOR_BUILD="$AR" RANLIB_FOR_BUILD="$RANLIB"

# GCC clears MAKEOVERRIDES at the top level. Pass the two local settings
# as part of the recursive make invocation in gcc/. Use the built-in specs
# and install the internal headers without rewriting the bootstrap headers.
gcc10_build_make() (
    cd "$GCC10_BUILD" || exit 1
    jobs=${BOOT_GCC10_JOBS:-1}
    case "$jobs" in '' | 0 | *[!0-9]*)
        echo "invalid GCC 10 parallelism: $jobs" >&2; exit 2
        ;;
    esac
    exec "$MAKE" "$@" -j"$jobs" MAKEINFO=true \
        "TARGET-gcc=cc1 xgcc libgcc-support GCC_PASSES=xgcc STMP_FIXINC=" \
        CPP="$CPP" CXXCPP="$CXXCPP" AR="$AR" RANLIB="$RANLIB" NM="$NM" \
        AR_FOR_BUILD="$AR_FOR_BUILD" RANLIB_FOR_BUILD="$RANLIB_FOR_BUILD" \
        CFLAGS="$CFLAGS" CXXFLAGS="$CXXFLAGS"
)
