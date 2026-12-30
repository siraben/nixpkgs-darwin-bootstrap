#!/usr/bin/env bash
# Each compiler builds its successor's programs and generators. The new
# xgcc then builds its own target libraries against the selected headers.
set -euo pipefail

source_dir=$1
compiler=$2
driver=$3
cctools_bin=$4
out=$5
version=$6
label=$7

target=x86_64-apple-darwin
bootstrap_share="$out/share/darwin-bootstrap"
sdk=${GCC_MODERN_SDK_PATH:?provide the target SDK}
make_tool=${BOOTSTRAP_MAKE:?provide the bootstrap Make executable}
jobs=${BOOTSTRAP_JOBS:-1}
patches=${GCC_MODERN_SOURCE_PATCHES:?provide the GCC patches}

test -x "$compiler/bin/g++"

prepare_sources() {
    # Preserve the release timestamps. Otherwise Make can try to rebuild
    # generated scanners with a host flex, which is outside this chain.
    mkdir src build
    cp -pR "$source_dir/." src
    chmod -R u+w src
    "$BOOT_PATCH" -p1 -d src < "$patches/gcc-$version-source-edits.patch"
    if [ "$label" = gcc10 ]; then
        "$BOOT_PATCH" -p1 -d src < "$patches/gcc-$version-cxx.patch"
        "$BOOT_PATCH" -p1 -d src < "$patches/gcc-$version-static-libgcc.patch"
        "$BOOT_PATCH" -p1 -d src/libgcc/config < "$patches/darwin-unwind.patch"
        mkdir build/bootstrap-sysroot
        cp -R "$GCC_MODERN_PREPARED_SYSROOT/." build/bootstrap-sysroot/include
    fi

    # GCC prefers bundled libraries to --with-* paths. Only the second
    # build of the latest release uses separately built prerequisites.
    if [ -n "${GCC_MODERN_EXTERNAL_GMP:-}" ]; then
        rm -rf src/gmp src/mpfr src/mpc
    else
        "$BOOT_PATCH" -p1 -d src < "$patches/prerequisites.patch"
    fi
}

mkdir -p "$bootstrap_share"
# Nix always starts in a fresh directory. Local replay can keep the
# sources and object files of a failed build of this release.
if [ "${GCC_MODERN_RESUME:-0}" = 1 ]; then
    test "$(cat src/gcc/BASE-VER)" = "$version"
else
    prepare_sources
fi
cd build

if [ -n "$cctools_bin" ]; then
    export NM="$cctools_bin/nm"
    export STRIP="$cctools_bin/strip" LIPO="$cctools_bin/lipo" OTOOL="$cctools_bin/otool"
else
    # A single architecture, no stripping, no shared target libraries.
    # Do not let configure search the host for optional cctools.
    : "${NM:?provide the seed symbol reader}"
    export STRIP=false LIPO=false OTOOL=false
fi
export AS="${GCC_MODERN_AS:?provide the target assembler}"
export LD="${GCC_MODERN_LD:?provide the target linker}"
export PATH="$compiler/bin:${AS%/*}:${LD%/*}:$PATH"
export CC="$compiler/bin/gcc" CXX="$compiler/bin/g++"
if [ "$label" = gcc10 ]; then
    # GCC 4.6 cannot parse the current SDK. Give it the bootstrap
    # headers while it compiles the next compiler and its generators.
    sysroot="$PWD/bootstrap-sysroot"
    headers=/include
    export MACOSX_DEPLOYMENT_TARGET=10.8
    # GCC 4.6 defaults to C90. GMP 6.3 needs C99 even in generator
    # recipes which do not pass CFLAGS_FOR_BUILD.
    CC="$CC -std=gnu99"
    standard=-std=gnu++0x
else
    # From GCC 10 onwards, configure checks the actual Darwin interfaces.
    sysroot="$sdk"
    headers=/usr/include
    export MACOSX_DEPLOYMENT_TARGET=10.15
    standard=-std=gnu++14
fi
includes="-isystem $sysroot$headers"
export CPP="$CC -E" CXXCPP="$CXX -E" CPPFLAGS="$includes"
export CC_FOR_BUILD="$CC $includes" CXX_FOR_BUILD="$CXX $includes"
export CPP_FOR_BUILD="$CC_FOR_BUILD -E"
# Give the garbage collector room for GCC's generated instruction tables.
export CFLAGS="-O1 -g0"
export CXXFLAGS="$CFLAGS $standard --param ggc-min-heapsize=131072 --param ggc-min-expand=100"
export CFLAGS_FOR_BUILD="$CFLAGS" CXXFLAGS_FOR_BUILD="$CXXFLAGS"
export GMP_CONFIGURE_ARGS=--disable-assembly

# The new compiler can read the SDK, including the actual pthread types.
# Keep its target headers separate from the ones still needed by GCC 4.6.
threads=--disable-threads
target_includes=$includes
if [ "${GCC_MODERN_THREADS:-single}" = posix ]; then
    threads=--enable-threads=posix
    sysroot=$sdk
    headers=/usr/include
    target_includes="-isystem $driver -isystem $sdk/usr/include"
    # Only the build-time generators are short-lived. Keep the installed
    # compiler optimized for subsequent C++ builds.
    # In a native build gcc/Makefile adds GENERATOR_CFLAGS after
    # ALL_CXXFLAGS, even for generators written in C++.
    export GENERATOR_CFLAGS=-O0
    export CFLAGS_FOR_BUILD="-O0 -g0" CXXFLAGS_FOR_BUILD="-O0 -g0 $standard"
fi

configure_compiler() {
    local libs=(--without-isl)
    if [ -n "${GCC_MODERN_EXTERNAL_GMP:-}" ]; then
        libs=(
            --with-gmp="$GCC_MODERN_EXTERNAL_GMP"
            --with-mpfr="${GCC_MODERN_EXTERNAL_MPFR:?}"
            --with-mpc="${GCC_MODERN_EXTERNAL_MPC:?}"
            --with-isl="${GCC_MODERN_EXTERNAL_ISL:?}"
        )
    fi
    ../src/configure --prefix="$out" \
        --build="$target" --host="$target" --target="$target" \
        --with-native-system-header-dir="$headers" --with-sysroot="$sysroot" \
        --enable-languages=c,c++ --disable-bootstrap --disable-multilib \
        --disable-fixincludes --disable-plugin --disable-lto --disable-analyzer \
        --disable-libatomic --disable-libgomp --disable-libitm \
        --disable-libquadmath --disable-libsanitizer --disable-libssp \
        --disable-vtable-verify --disable-decimal-float --disable-float128 \
        --disable-libstdcxx-pch --disable-nls --disable-shared "$threads" \
        --disable-dependency-tracking "${libs[@]}" MAKEINFO=true
}

# GCC clears MAKEOVERRIDES. Pass each setting to the make that uses
# it. Skip fixincludes in gcc and stop libgcc from adding -g after
# our -g0, which would record temporary names in both archives.
build() {
    MAKEFLAGS="" "$make_tool" -j"$jobs" MAKEINFO=true \
        "TARGET-gcc=cc1 cc1plus xgcc xg++ collect2 libgcc-support STMP_FIXINC=" \
        "TARGET-target-libgcc=all LIBGCC2_DEBUG_CFLAGS=" \
        CFLAGS_FOR_TARGET="-O2 -g0 $target_includes" CXXFLAGS_FOR_TARGET="-O2 -g0 $target_includes" \
        CRTSTUFF_T_CFLAGS="$target_includes" LIBGCC2_INCLUDES="$target_includes" \
        LDFLAGS_FOR_TARGET="-Wl,-adhoc_codesign,-syslibroot,$sdk" "$@"
}

build_target_libraries() {
    # Without fixincludes, syslimits.h finishes the include_next chain.
    if [ -f gcc/include-fixed/limits.h ] && [ ! -f gcc/include-fixed/syslimits.h ]; then
        cp ../src/gcc/gsyslimits.h gcc/include-fixed/syslimits.h
    fi
    build all-target-libgcc 2>&1 | tee "$bootstrap_share/make-target-libgcc.log"
    cp "$target/libgcc/libgcc.a" gcc/libgcc.a
    printf 'int main(void) { return 0; }\n' > target-link-probe.c
    ./gcc/xgcc -B./gcc/ -isystem "$sysroot$headers" -Wl,-adhoc_codesign,-syslibroot,"$sdk" \
        target-link-probe.c -o target-link-probe
    ./target-link-probe
    build all-target-libstdc++-v3 2>&1 | tee "$bootstrap_share/make-target-libstdcxx.log"
}

package_modern_compiler() {
    local gcc_build_dir="$PWD/gcc"
    local libstdcxx_build_dir="$PWD/$target/libstdc++-v3"
    local gcc_tool_dir="$out/libexec/gcc/$target/$version"
    local gcc_runtime_dir="$out/lib/gcc/$target/$version"

    mkdir -p "$out/bin" "$gcc_tool_dir" "$gcc_runtime_dir"
    cp "$gcc_build_dir"/{xgcc,xg++,cc1,cc1plus,collect2} "$gcc_tool_dir/"
    ln -sf "$AS" "$gcc_tool_dir/as"
    ln -sf "$LD" "$gcc_tool_dir/ld"
    ln -sf "$NM" "$gcc_tool_dir/nm"
    if [ -d "$gcc_build_dir/include" ]; then
        cp -R "$gcc_build_dir/include" "$gcc_runtime_dir/"
    fi
    if [ -d "$gcc_build_dir/include-fixed" ]; then
        cp -R "$gcc_build_dir/include-fixed" "$gcc_runtime_dir/"
    fi

    local cxx_include="$out/include/c++/$version"
    mkdir -p "$cxx_include"
    cp "$target/libgcc/libgcc.a" "$target/libgcc/libgcov.a" "$gcc_runtime_dir/"
    if LC_ALL=C grep -Fq "$PWD/" "$gcc_runtime_dir"/lib{gcc,gcov}.a; then
        echo "libgcc or libgcov records the build directory" >&2
        return 1
    fi
    cp "$libstdcxx_build_dir/src/.libs/libstdc++.a" \
        "$libstdcxx_build_dir/libsupc++/.libs/libsupc++.a" "$out/lib/"
    cp -RL "$libstdcxx_build_dir/include/." "$cxx_include/"
    find "$PWD/../src/libstdc++-v3/libsupc++" -maxdepth 1 -type f \
        \( -name '*.h' -o ! -name '*.*' \) \
        -exec cp {} "$cxx_include/" \;
    "$AR" t "$gcc_runtime_dir/libgcc.a" > "$bootstrap_share/libgcc.members"
    grep -q '^_divdi3[.]o$' "$bootstrap_share/libgcc.members"
    test -f "$cxx_include/type_traits"

    # Use Darwin's SDK for clients, including its exact ABI types.
    cp "$driver/darwin.specs" "$bootstrap_share/"
    if [ "$label" = gcc10 ]; then
        cp -R "$driver/sys" "$bootstrap_share/"
    fi
    {
        printf '#!%s\ntarget=%q\nversion=%q\nsdk=%q\n' "$BASH" "$target" "$version" "$sdk"
        cat "$driver/wrapper.sh"
    } > "$out/bin/gcc"
    chmod +x "$out/bin/gcc"
    ln -sf gcc "$out/bin/g++"
}

check_compiler() {
    local tool
    printf '#error deliberate-stop\n' > reject.c
    printf '#define VALUE 42\n' > answer.h
    cat > smoke.c << 'C'
#include <stdio.h>
#include <sys/stat.h>
#include "answer.h"
int answer(void) {
    struct stat st;
    return stat("smoke.c", &st) == 0 ? VALUE : 0;
}
C
    cat > smoke.cc << 'CXX'
#include <stdexcept>
extern "C" int answer(void);
int main() {
    volatile __int128 divisor = 2;
    try {
        if (answer() == 42 && (__int128)84 / divisor == 42)
            throw std::runtime_error("caught");
    } catch (const std::exception &) {
        return 0;
    }
    return 1;
}
CXX
    for tool in gcc g++; do
        "$out/bin/$tool" -dumpversion > "$bootstrap_share/$tool-version.stdout"
        "$out/bin/$tool" -E smoke.c > smoke.i
        grep -q '? 42 : 0' smoke.i
        "$out/bin/$tool" -MM smoke.c > smoke.d
        grep -q 'answer[.]h' smoke.d
        if "$out/bin/$tool" -E reject.c > /dev/null 2> reject.log; then
            echo "$tool ignored #error" >&2
            exit 1
        fi
        grep -q deliberate-stop reject.log
        if "$out/bin/$tool" -E -include missing-bootstrap-header.h smoke.c > /dev/null 2> missing.log; then
            echo "$tool accepted a missing header" >&2
            exit 1
        fi
        grep -q missing-bootstrap-header.h missing.log
    done
    "$out/bin/gcc" -c smoke.c -o smoke.o
    "$out/bin/g++" smoke.cc smoke.o -o "$bootstrap_share/smoke"
    "$bootstrap_share/smoke"
}

if [ "${GCC_MODERN_RESUME:-0}" != 1 ] || [ ! -s Makefile ]; then
    configure_compiler 2>&1 | tee "$bootstrap_share/configure.log"
fi
build all-gcc 2>&1 | tee "$bootstrap_share/make.log"
build_target_libraries
package_modern_compiler
check_compiler
