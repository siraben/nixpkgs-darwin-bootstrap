#!/usr/bin/env bash
# Each compiler builds its successor's programs and generators. The new
# xgcc then builds its own target libraries, using the same staged headers.
set -euo pipefail

source_dir=$1
compiler=$2
driver_body=$3
cctools_bin=$4
out=$5
version=$6
label=$7

target=x86_64-apple-darwin
bootstrap_share="$out/share/darwin-bootstrap"
sdk=${GCC_MODERN_SDK_PATH:?provide the target SDK}
make_tool=${BOOTSTRAP_MAKE:?provide the bootstrap Make executable}
jobs=${BOOTSTRAP_JOBS:-1}
build_runtime=${GCC_MODERN_BUILD_TARGET_LIBS:-0}
patches=${GCC_MODERN_SOURCE_PATCHES:?provide the GCC patches}

test -x "$compiler/bin/g++"
runtimes=("$compiler/lib/gcc/$target"/*/libgcc.a)
if [ "${#runtimes[@]}" -ne 1 ] || [ ! -s "${runtimes[0]}" ]; then
    echo "$label needs one target libgcc.a under $compiler/lib/gcc/$target" >&2
    exit 1
fi
gcc_lib_dir=${runtimes[0]%/*}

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
    fi

    # GCC prefers bundled libraries to --with-* paths. Only the second
    # build of the latest release uses separately built prerequisites.
    if [ "$build_runtime" = 0 ]; then
        rm -rf src/gmp src/mpfr src/mpc src/isl
    else
        rm -rf src/isl
        "$BOOT_PATCH" -p1 -d src < "$patches/prerequisites.patch"
    fi
    mkdir build/bootstrap-sysroot
    cp -R "$GCC_MODERN_PREPARED_SYSROOT/." build/bootstrap-sysroot/include
}

mkdir -p "$bootstrap_share"
if [ "${GCC_MODERN_RESUME:-0}" != 1 ]; then
    prepare_sources
fi
cd build
sysroot="$PWD/bootstrap-sysroot"
includes="-isystem $sysroot/include"

export AR="$cctools_bin/ar" NM="$cctools_bin/nm" RANLIB="$cctools_bin/ranlib"
export STRIP="$cctools_bin/strip" LIPO="$cctools_bin/lipo" OTOOL="$cctools_bin/otool"
export AS="${GCC_MODERN_AS:?provide the target assembler}"
export LD="${GCC_MODERN_LD:?provide the target linker}"
export PATH="$compiler/bin:${AS%/*}:${LD%/*}:$cctools_bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=10.8
export CC="$compiler/bin/gcc" CXX="$compiler/bin/g++"
if [ "$label" = gcc10 ]; then
    # GCC 4.6 defaults to C90. GMP 6.3 needs C99 even in generator
    # recipes which do not pass CFLAGS_FOR_BUILD.
    CC="$CC -std=gnu99"
    standard=-std=gnu++0x
else
    standard=-std=gnu++14
    # The staged libc supplies fork and exec, but no spawn.h.
    export ac_cv_header_spawn_h=no ac_cv_func_posix_spawn=no ac_cv_func_posix_spawnp=no
fi
export CPP="$CC -E" CXXCPP="$CXX -E" CPPFLAGS="$includes"
export CC_FOR_BUILD="$CC $includes" CXX_FOR_BUILD="$CXX $includes"
export CPP_FOR_BUILD="$CC_FOR_BUILD -E"
# Give the garbage collector room for GCC's generated instruction tables.
export CFLAGS="-O1 -g0"
export CXXFLAGS="$CFLAGS $standard --param ggc-min-heapsize=131072 --param ggc-min-expand=100"
export CFLAGS_FOR_BUILD="$CFLAGS" CXXFLAGS_FOR_BUILD="$CXXFLAGS"
export GMP_CONFIGURE_ARGS=--disable-assembly

configure_compiler() {
    local libs=(--without-isl)
    if [ "$build_runtime" = 0 ]; then
        libs=(
            --with-gmp="$GCC_MODERN_EXTERNAL_GMP"
            --with-mpfr="$GCC_MODERN_EXTERNAL_MPFR"
            --with-mpc="$GCC_MODERN_EXTERNAL_MPC"
            --with-isl="$GCC_MODERN_EXTERNAL_ISL"
        )
    fi
    ../src/configure --prefix="$out" \
        --build="$target" --host="$target" --target="$target" \
        --with-native-system-header-dir=/include --with-sysroot="$sysroot" \
        --enable-languages=c,c++ --disable-bootstrap --disable-multilib \
        --disable-fixincludes --disable-plugin --disable-lto --disable-analyzer \
        --disable-libatomic --disable-libgomp --disable-libitm \
        --disable-libquadmath --disable-libsanitizer --disable-libssp \
        --disable-vtable-verify --disable-decimal-float --disable-float128 \
        --disable-libstdcxx-pch --disable-nls --disable-shared --disable-threads \
        --disable-dependency-tracking "${libs[@]}" MAKEINFO=true
}

# Pass the targets via TARGET-gcc so they reach the recursive Make.
# The staged headers need no fixincludes. Use GCC's own syslimits.h
# to finish the include_next chain before building the runtime.
build() {
    MAKEFLAGS="" "$make_tool" -j"$jobs" MAKEINFO=true \
        "TARGET-gcc=cc1 cc1plus xgcc xg++ collect2 libgcc-support STMP_FIXINC=" \
        CFLAGS_FOR_TARGET="-O2 -g0 $includes" CXXFLAGS_FOR_TARGET="-O2 -g0 $includes" \
        CRTSTUFF_T_CFLAGS="$includes" LIBGCC2_INCLUDES="$includes" \
        LDFLAGS_FOR_TARGET="-Wl,-adhoc_codesign,-syslibroot,$sdk" "$@"
}

build_target_libraries() {
    if [ -f gcc/include-fixed/limits.h ] && [ ! -f gcc/include-fixed/syslimits.h ]; then
        cp ../src/gcc/gsyslimits.h gcc/include-fixed/syslimits.h
    fi
    build all-target-libgcc 2>&1 | tee "$bootstrap_share/make-target-libgcc.log"
    cp "$target/libgcc/libgcc.a" gcc/libgcc.a
    printf 'int main(void) { return 0; }\n' > target-link-probe.c
    ./gcc/xgcc -B./gcc/ -isystem "$sysroot/include" -Wl,-adhoc_codesign,-syslibroot,"$sdk" \
        target-link-probe.c -o target-link-probe
    ./target-link-probe
    build all-target-libstdc++-v3 2>&1 | tee "$bootstrap_share/make-target-libstdcxx.log"
}

package_modern_compiler() {
    local tool
    local gcc_build_dir="$PWD/gcc"
    local libstdcxx_build_dir="$PWD/$target/libstdc++-v3"
    local gcc_tool_dir="$out/libexec/gcc/$target/$version"
    local gcc_runtime_dir="$out/lib/gcc/$target/$version"

    test -x "$gcc_build_dir/xgcc"
    test -x "$gcc_build_dir/xg++"
    test -x "$gcc_build_dir/cc1"
    test -x "$gcc_build_dir/cc1plus"

    mkdir -p "$out/bin" "$gcc_tool_dir" "$gcc_runtime_dir" "$out/lib" "$out/include" "$out/$target"
    cp "$gcc_build_dir/xgcc" "$gcc_build_dir/xg++" "$gcc_build_dir/cc1" "$gcc_build_dir/cc1plus" "$gcc_tool_dir/"
    ln -sf "$AS" "$gcc_tool_dir/as"
    for tool in collect2 collect-ld nm; do
        if [ -e "$gcc_build_dir/$tool" ]; then
            cp "$gcc_build_dir/$tool" "$gcc_tool_dir/"
        fi
    done
    if [ -d "$gcc_build_dir/include" ]; then
        cp -R "$gcc_build_dir/include" "$gcc_runtime_dir/"
    fi
    if [ -d "$gcc_build_dir/include-fixed" ]; then
        cp -R "$gcc_build_dir/include-fixed" "$gcc_runtime_dir/"
    fi
    # A same-version rebuild can reuse its predecessor's runtime.
    local cxx_include="$out/include/c++/$version"
    mkdir -p "$cxx_include"
    if [ "$build_runtime" = 1 ]; then
        cp "$target/libgcc/libgcc.a" "$target/libgcc/libgcov.a" "$gcc_runtime_dir/"
        cp "$libstdcxx_build_dir/src/.libs/libstdc++.a" \
            "$libstdcxx_build_dir/libsupc++/.libs/libsupc++.a" "$out/lib/"
        cp -RL "$libstdcxx_build_dir/include/." "$cxx_include/"
        find "$PWD/../src/libstdc++-v3/libsupc++" -maxdepth 1 -type f \
            \( -name '*.h' -o ! -name '*.*' \) \
            -exec cp {} "$cxx_include/" \;
    else
        test "${gcc_lib_dir##*/}" = "$version"
        cp "$gcc_lib_dir/libgcc.a" "$gcc_lib_dir/libgcov.a" "$gcc_runtime_dir/"
        cp "$compiler/lib/libstdc++.a" "$compiler/lib/libsupc++.a" "$out/lib/"
        cp -R "$compiler/include/c++/$version/." "$cxx_include/"
    fi
    "$AR" t "$gcc_runtime_dir/libgcc.a" > "$bootstrap_share/libgcc.members"
    grep -q '^_divdi3[.]o$' "$bootstrap_share/libgcc.members"
    test -f "$cxx_include/type_traits"
    cp -R "$sysroot/include" "$out/$target/"

    # Use one driver for gcc and g++. Bind external tools at install time.
    {
        printf '#!%s\ntarget=%q\nversion=%q\nsdk=%q\nld=%q\n' "$BASH" "$target" "$version" "$sdk" "$LD"
        cat "$driver_body"
    } > "$out/bin/gcc"
    chmod +x "$out/bin/gcc"
    ln -sf gcc "$out/bin/g++"

}

check_compiler() {
    local tool
    printf '#error deliberate-stop\n' > reject.c
    printf '#define VALUE 42\n' > answer.h
    cat > smoke.c << 'C'
#include "answer.h"
int answer(void) { return VALUE; }
C
    cat > smoke.cc << 'CXX'
extern "C" int answer(void);
int main() {
    volatile __int128 divisor = 2;
    return answer() != 42 || ((__int128)84 / divisor != 42);
}
CXX
    for tool in gcc g++; do
        "$out/bin/$tool" -dumpversion > "$bootstrap_share/$tool-version.stdout"
        "$out/bin/$tool" -E smoke.c > smoke.i
        grep -q 'return 42' smoke.i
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

if [ "${GCC_MODERN_RESUME:-0}" != 1 ] || [ ! -f Makefile ]; then
    configure_compiler 2>&1 | tee "$bootstrap_share/configure.log"
fi
build all-gcc 2>&1 | tee "$bootstrap_share/make.log"
if [ "$build_runtime" = 1 ]; then
    build_target_libraries
fi
package_modern_compiler
check_compiler
