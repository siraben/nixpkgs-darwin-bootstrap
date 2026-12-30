#!/usr/bin/env bash
set -euo pipefail

# The ELF bootstrap and the Mach-O toolchain use the same GCC sources
# and runtime targets. Only the assembler and archive format change.
format=$1
all_gcc=$2
tcc=$3
out=$4
gcc_version=$5
target=x86_64-apple-darwin
headers="$tcc/include/tcc-darwin-bootstrap"

soft_fp_objects=(
    addtf3 divtf3 eqtf2 getf2 letf2 multf3 negtf2 subtf3 unordtf2
    fixtfsi fixunstfsi floatsitf floatunsitf fixtfdi fixunstfdi floatditf floatunditf
    fixtfti fixunstfti floattitf floatuntitf extendsftf2 extenddftf2 extendxftf2
    trunctfsf2 trunctfdf2 trunctfxf2
)
eh_objects=(unwind-dw2 unwind-dw2-fde-darwin unwind-sjlj unwind-c emutls)

export LC_ALL=C LANG=C MACOSX_DEPLOYMENT_TARGET=10.6
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH
# Nix installs the compiler into its output tree. Keep temporary links
# under the build directory so the signer never touches a store input.
export TMPDIR="${NIX_BUILD_TOP:-$PWD}/tmp" TCC_DARWIN_CACHE_DIR="$PWD/tcc-cache"
gcc="$all_gcc/share/darwin-bootstrap/work/build/gcc"
share="$out/share/darwin-bootstrap"
lib="$out/lib/gcc/$target/$gcc_version"
mkdir -p "$TMPDIR" "$TCC_DARWIN_CACHE_DIR" "$lib" "$share"

# Keep the previous build read-only. Use the released source tree and
# GCC's own include search order, with a private libgcc.mvars overlay.
ln -s "$all_gcc/share/darwin-bootstrap/work/src" src
mkdir -p build/gcc "build/$target/libgcc"
cp "$gcc/libgcc.mvars" build/gcc/
chmod u+w build/gcc/libgcc.mvars
# Both builds use the released drivers. Their -B directory supplies
# the front ends and selects exactly one assembler and linker.
tools="$out/libexec/gcc/$target/$gcc_version"
mkdir -p "$tools"
for program in xgcc g++ cc1 cc1plus; do
    ln -s "$gcc/$program" "$tools/$program"
done
target_cc="$tools/xgcc -B$tools/ -nostdinc"
cat >> build/gcc/libgcc.mvars << 'EOF'
LIBGCC2_CFLAGS := $(filter-out -pipe -g -g0,$(LIBGCC2_CFLAGS))
TARGET_LIBGCC2_CFLAGS := $(filter-out -pipe,$(TARGET_LIBGCC2_CFLAGS))
EOF
case "$format" in
    elf)
        export AR="$tcc/libexec/boot-ar" BOOT_AR="$tcc/libexec/boot-ar"
        # TinyCC implements the original eight XMM registers and SSE2.
        cat >> build/gcc/libgcc.mvars << 'EOF'
LIBGCC2_CFLAGS += -fno-asynchronous-unwind-tables -fno-unwind-tables
LIBGCC2_CFLAGS += -mno-sse3 -ffixed-xmm8 -ffixed-xmm9 -ffixed-xmm10 -ffixed-xmm11 -ffixed-xmm12 -ffixed-xmm13 -ffixed-xmm14 -ffixed-xmm15
EOF
        filter_source=$6
        assembler=$7
        "$tcc/bin/tcc-darwin-cc" "$filter_source" -o "$tools/as-filter"
        {
            printf '#!%s\nfilter=%q\ntcc=%q\n' "$BASH" "$tools/as-filter" "$tcc/bin/tcc-darwin-cc"
            cat "$assembler"
        } > "$tools/as"
        chmod +x "$tools/as"
        ln -s "$tcc/bin/tcc-darwin-cc" "$tools/ld"
        target_cc="$target_cc -pipe -nostartfiles -nodefaultlibs"
        ;;
    macho)
        # The release lives in the preceding store output. Patch only
        # our private copy of the Darwin frame lookup implementation.
        frame=unwind-dw2-fde-darwin.c
        cp "src/gcc/$frame" "build/$target/libgcc/$frame"
        chmod u+w "build/$target/libgcc/$frame"
        "$BOOT_PATCH" -p1 -d "build/$target/libgcc" < "$6"
        cat >> build/gcc/libgcc.mvars << 'EOF'
LIB2ADDEH := $(subst $(gcc_srcdir)/unwind-dw2-fde-darwin.c,./unwind-dw2-fde-darwin.c,$(LIB2ADDEH))
EOF
        ln -s "$AS" "$tools/as"
        ln -s "$LD" "$tools/collect2"
        target_cc="$target_cc -Wl,-adhoc_codesign"
        export ZERO_AR_DATE=1
        ;;
    *)
        echo "unsupported GCC runtime format: $format" >&2
        exit 2
        ;;
esac

cd "build/$target/libgcc"
target_cc="$target_cc -I../../gcc -I$gcc -isystem $gcc/include -isystem $headers"
export CC="$target_cc" CPP="$target_cc -E" CFLAGS=-O2
sh ../../../src/libgcc/configure \
    --cache-file=./config.cache \
    --prefix="$out" \
    --with-native-system-header-dir="$headers" \
    --with-build-sysroot="$headers" \
    --disable-threads --disable-bootstrap \
    --disable-shared \
    --disable-multilib \
    --disable-nls \
    --enable-languages=c \
    --program-transform-name=s,y,y, \
    --disable-option-checking \
    --with-target-subdir=x86_64-apple-darwin \
    --build=x86_64-apple-darwin \
    --host=x86_64-apple-darwin \
    --target=x86_64-apple-darwin \
    --srcdir=../../../src/libgcc \
    > "$share/configure-libgcc.stdout" \
    2> "$share/configure-libgcc.stderr" || {
        tail -n 18 "$share/configure-libgcc.stdout" "$share/configure-libgcc.stderr" >&2
        exit 1
    }

"$MAKE" -j"${BOOT_GCC46_JOBS:-1}" MAKEINFO=true \
    > "$share/make-all-target-libgcc.stdout" \
    2> "$share/make-all-target-libgcc.stderr" || {
        tail -n 18 "$share/make-all-target-libgcc.stderr" >&2
        exit 1
    }

test -s libgcc.a
test -s libgcov.a
"$AR" t libgcc.a > "$share/libgcc.members"
"$AR" t libgcov.a > "$share/libgcov.members"
for obj in _muldi3 _powitf2 _muldc3 _divsc3 _fixunsxfsi _floatdisf "${eh_objects[@]}" "${soft_fp_objects[@]}"; do
    grep -Fxq "$obj.o" "$share/libgcc.members"
done

for obj in _gcov _gcov_merge_add _gcov_merge_ior; do
    grep -Fxq "$obj.o" "$share/libgcov.members"
done
cp libgcc.a libgcov.a "$lib/"
case "$format" in
    macho) magic=cffaedfe ;;
    elf) magic=7f454c46 ;;
esac
test "$(od -An -tx1 -N4 _muldi3.o | tr -d ' \n')" = "$magic"
