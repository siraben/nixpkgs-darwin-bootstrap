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
# GCC 4.6 sends piped assembly to as without a file argument. Both
# bootstrap assemblers need a filename. Keep the .s file until assembly.
cat >>build/gcc/libgcc.mvars <<'EOF'
LIBGCC2_CFLAGS := $(filter-out -pipe -g -g0,$(LIBGCC2_CFLAGS))
TARGET_LIBGCC2_CFLAGS := $(filter-out -pipe,$(TARGET_LIBGCC2_CFLAGS))
EOF

case "$format" in
  elf)
    as_filter_src=$6
    xgcc_wrapper=$7
    export AR="$tcc/libexec/boot-ar" BOOT_AR="$tcc/libexec/boot-ar"
    mkdir -p "$lib/libgcc-objects"
    # TinyCC implements the original eight XMM registers and SSE2.
    cat >>build/gcc/libgcc.mvars <<'EOF'
LIBGCC2_CFLAGS += -fno-asynchronous-unwind-tables -fno-unwind-tables
LIBGCC2_CFLAGS += -mno-sse3 -ffixed-xmm8 -ffixed-xmm9 -ffixed-xmm10 -ffixed-xmm11 -ffixed-xmm12 -ffixed-xmm13 -ffixed-xmm14 -ffixed-xmm15
EOF
    export GCC46_PHASE36_CC1="$gcc/cc1"
    export GCC46_PHASE36_AS="$PWD/build/gcc/as-filter"
    export GCC46_PHASE36_TCC="$tcc/bin/tcc-darwin-cc"
    export GCC46_PHASE36_VERSION="$gcc_version"
    "$GCC46_PHASE36_TCC" "$as_filter_src" -o "$GCC46_PHASE36_AS"
    target_cc="$BASH $xgcc_wrapper"
    ;;
  macho)
    # The compiler emits Darwin assembly in both builds. Select the
    # target assembler directly and let Darwin ld handle Mach-O links.
    tools="$out/libexec/gcc/$target/$gcc_version"
    mkdir -p "$tools"
    for program in xgcc g++ cc1 cc1plus; do
      ln -s "$gcc/$program" "$tools/$program"
    done
    ln -s "$AS" "$tools/as"
    ln -s "$LD" "$tools/collect2"
    target_cc="$tools/xgcc -B$tools/ -nostdinc"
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
  >"$share/configure-libgcc.stdout" \
  2>"$share/configure-libgcc.stderr" || {
    tail -n 18 "$share/configure-libgcc.stdout" "$share/configure-libgcc.stderr" >&2
    exit 1
  }

"$MAKE" -j"${BOOT_GCC46_JOBS:-1}" MAKEINFO=true \
  >"$share/make-all-target-libgcc.stdout" \
  2>"$share/make-all-target-libgcc.stderr" || {
    tail -n 18 "$share/make-all-target-libgcc.stderr" >&2
    exit 1
  }

test -s libgcc.a
test -s libgcov.a
"$AR" t libgcc.a >"$share/libgcc.members"
"$AR" t libgcov.a >"$share/libgcov.members"
for obj in _muldi3 _powitf2 _muldc3 _divsc3 _fixunsxfsi _floatdisf "${eh_objects[@]}" "${soft_fp_objects[@]}"; do
  grep -Fxq "$obj.o" "$share/libgcc.members"
done

for obj in _gcov _gcov_merge_add _gcov_merge_ior; do
  grep -Fxq "$obj.o" "$share/libgcov.members"
done
cp libgcc.a libgcov.a "$lib/"
if [ "$format" = macho ]; then
  test "$(od -An -tx1 -N4 _muldi3.o | tr -d ' \n')" = cffaedfe
  exit 0
fi

# The ELF linker selects individual members at link time.
while IFS= read -r member; do
  case "$member" in
    *.o)
      test "$(od -An -tx1 -N4 "$member" | tr -d ' \n')" = "7f454c46"
      cp "$member" "$lib/libgcc-objects/"
      ;;
    *)
      echo "unexpected libgcc archive member: $member" >&2; exit 1
      ;;
  esac
done <"$share/libgcc.members"
cp _muldi3.o \
  unwind-dw2.o unwind-dw2-fde-darwin.o unwind-sjlj.o unwind-c.o emutls.o \
  addtf3.o divtf3.o multf3.o fixtfdi.o extendsftf2.o trunctfdf2.o \
  "$share/"
