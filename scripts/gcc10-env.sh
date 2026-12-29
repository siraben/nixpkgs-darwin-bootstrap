# shellcheck shell=sh
# Shared host and build tools for GCC 10. The libgcc recipe selects
# Darwin binary tools separately for the target archive.
ROOT="${ROOT:?gcc10-env.sh: ROOT must be set}"
TARGET="${TARGET:-$ROOT/target}"

export TARGET
export PATH="$TARGET/bin:/usr/bin:/bin"
export BOOT_AR="$TARGET/bin/boot-ar"
GCC10_SRC="$TARGET/gcc10-source"
GCC10_BUILD="$TARGET/work/gcc10-all-gcc/build"
GCC10_INSTALL="$TARGET/work/gcc10-all-gcc/install"
GCC10_SYS="$TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
export GCC10_SRC GCC10_BUILD GCC10_INSTALL GCC10_SYS

export LC_ALL=C
export MACOSX_DEPLOYMENT_TARGET=10.6
export CONFIG_SITE="$ROOT/sources/gcc10-darwin/config.site"
# Archive-resolve symbol cache lives UNDER $TARGET so a clean/scratch build gets
# a fresh cache — keying it at $ROOT let a TARGET=/tmp/... verify run reuse (and
# inherit stale/flaked member TSVs from) a previous build's cache.
export TCC_DARWIN_CACHE_DIR="${TCC_DARWIN_CACHE_DIR:-$TARGET/work/.tcc-darwin-archive-cache}"

export CC="$TARGET/bin/tcc-darwin-cc"
export CXX="$TARGET/gcc46-cxx/bin/g++"
export CPP="$ROOT/scripts/tcc-cpp"
export CXXCPP="$ROOT/scripts/gxx-cpp"
export CC_FOR_BUILD="$CC"
export CXX_FOR_BUILD="$CXX"

# -O0 without -g keeps cc1plus (running under Rosetta 2) tractable. Generated
# files such as insn-emit.c have a ~1.2 GB live GGC heap; GCC 4.6's default
# ~4 MB threshold causes repeated whole-heap collections. Raise the thresholds
# to avoid GC thrashing (see docs/STATUS.md). Pass these flags on the make
# command line to override configure-baked flags; existing -g objects are safe
# to retain when resuming. -fpermissive downgrades GCC 10's C++11 narrowing
# errors that GCC 4.6 cc1plus treats as hard errors.
GCC10_GGC="--param ggc-min-heapsize=1048576 --param ggc-min-expand=400"
export GCC10_GGC
export CXXFLAGS="-O0 -std=gnu++0x -mno-sse3 -fpermissive $GCC10_GGC"
export CFLAGS="-O0 $GCC10_GGC"

# Use the chain's own GNU Make explicitly, not whatever `make` is on PATH, so
# these scripts are faithful even when run standalone (outside build.sh's PATH).
export MAKE="${MAKE:-$TARGET/bin/make}"

export AR="$BOOT_AR"
export RANLIB="$ROOT/scripts/boot-ranlib"
export AR_FOR_BUILD="$AR"
export RANLIB_FOR_BUILD="$RANLIB"
export NM=/usr/bin/nm
export STRIP=/usr/bin/strip
export LIPO=/usr/bin/lipo
export OTOOL=/usr/bin/otool

# GCC clears MAKEOVERRIDES at the top level. Pass the two local settings
# as part of the recursive make invocation in gcc/. Use the built-in specs
# and install the internal headers without rewriting the bootstrap headers.
gcc10_build_make() (
    cd "$GCC10_BUILD" || exit 1
    jobs=${BOOT_GCC10_JOBS:-1}
    case "$jobs" in ''|0|*[!0-9]*) echo "invalid GCC 10 parallelism: $jobs" >&2; exit 2 ;; esac
    exec "$MAKE" "$@" -j"$jobs" MAKEINFO=true \
        "TARGET-gcc=cc1 xgcc libgcc-support GCC_PASSES=xgcc STMP_FIXINC=" \
        NATIVE_SYSTEM_HEADER_DIR="$GCC10_SYS" \
        CPP="$CPP" CXXCPP="$CXXCPP" AR="$AR" RANLIB="$RANLIB" NM="$NM" \
        AR_FOR_BUILD="$AR_FOR_BUILD" RANLIB_FOR_BUILD="$RANLIB_FOR_BUILD" \
        CFLAGS="$CFLAGS" CXXFLAGS="$CXXFLAGS"
)
