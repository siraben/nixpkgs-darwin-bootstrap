# shellcheck shell=bash
# Build the two archives Clang looks up before libc++ exists. Use
# compiler-rt's source selection without probing Xcode or other SDKs.
set -eu -o pipefail
: "${src:?}" "${arch:?}" "${out:?}" "${rtProject:?}"
export src out
rt="$src/compiler-rt"

# The Darwin source filter compares assembly against C files in the
# current source directory. Give it a writable copy of just builtins.
cmake -E copy_directory "$rt/lib/builtins" builtins
chmod u+w builtins builtins/aarch64
rm builtins/CMakeLists.txt
cp "$rtProject" builtins/CMakeLists.txt
sed -n '/^set(GENERIC_SOURCES$/,/^endif () # if (NOT MSVC)$/p' \
    "$rt/lib/builtins/CMakeLists.txt" > builtins/builtins.cmake
if [[ $arch == arm64 ]]; then
    # LLVM 21's outline helpers use unmangled names. Clang emits a
    # Mach-O leading underscore at their call sites. Match it here.
    rm builtins/aarch64/lse.S
    sed 's/^#define NAME(BASE) \(GLUE4(.*)\)$/#define NAME(BASE) SYMBOL_NAME(\1)/' \
        "$rt/lib/builtins/aarch64/lse.S" > builtins/aarch64/lse.S
    sed -n '/^set(aarch64_SOURCES$/,/^set(arm64_SOURCES /p' \
        "$rt/lib/builtins/CMakeLists.txt" >> builtins/builtins.cmake
fi
sed -n '/^set(PROFILE_SOURCES$/,/^ *)$/p' \
    "$rt/lib/profile/CMakeLists.txt" > builtins/profile.cmake

cmake -S builtins -B build -G 'Unix Makefiles' \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_RULE_MESSAGES=OFF \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DCMAKE_FIND_USE_CMAKE_SYSTEM_PATH=OFF -DCMAKE_OSX_SYSROOT="$SDKROOT" \
    -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_AR="$AR" -DCMAKE_RANLIB="$RANLIB" -DCMAKE_NM="$NM" -DCMAKE_LINKER="$LD" \
    -DCMAKE_ASM_COMPILER="$CC" -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX"
make -C build -j"$NIX_BUILD_CORES"

(
    cd "$out/lib"
    ln -s darwin/libclang_rt.{,profile_}osx.a .
)

# The SDK already exports many builtins. Exercise a pair absent from
# libSystem and confirm that Clang found both archives on its own.
cat > half.c << 'EOF_C'
extern __bf16 __truncsfbf2(float);
extern float __extendbfsf2(__bf16);
int main(void)
{
#ifdef __aarch64__
    unsigned long n = 40;
    if (__atomic_fetch_add(&n, 2ul, __ATOMIC_ACQ_REL) != 40 || n != 42) return 1;
#endif
    return __extendbfsf2(__truncsfbf2(3.5f)) != 3.5f;
}
EOF_C
# All Apple silicon has LSE. Target the base architecture here so
# Clang calls the archive helper instead of inlining the instruction.
cpu=()
if [[ $arch == arm64 ]]; then
    cpu=(-mcpu=generic -march=armv8-a+nolse -moutline-atomics)
fi
"$CC" "${cpu[@]}" -arch "$arch" -isysroot "$SDKROOT" -resource-dir "$out" \
    -fprofile-instr-generate -Wl,-adhoc_codesign,-map,half.map half.c -o half
grep -Fq 'libclang_rt.osx.a(truncsfbf2.c.o)' half.map
grep -Fq 'libclang_rt.profile_osx.a(InstrProfilingRuntime.cpp.o)' half.map
if [[ $arch == arm64 ]]; then
    grep -Fq 'libclang_rt.osx.a(outline_atomic_ldadd8_4.S.o)' half.map
fi
llvm-otool -l half > commands
grep -q LC_CODE_SIGNATURE commands
LLVM_PROFILE_FILE="$PWD/half.profraw" ./half
test -s half.profraw
