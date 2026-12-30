# shellcheck shell=bash
# Build the two archives Clang looks up before libc++ exists. Use
# compiler-rt's source selection without probing Xcode or other SDKs.
set -eu -o pipefail
: "${src:?}" "${arch:?}" "${out:?}" "${rtProject:?}" "${rtProbe:?}"
export src out
rt="$src/compiler-rt"

# The Darwin source filter compares assembly against C files in the
# current source directory. Give it a writable copy of just builtins.
cmake -E copy_directory "$rt/lib/builtins" builtins
chmod u+w builtins
rm builtins/CMakeLists.txt
cp "$rtProject" builtins/CMakeLists.txt
sed -n '/^set(GENERIC_SOURCES$/,/^endif () # if (NOT MSVC)$/p' \
    "$rt/lib/builtins/CMakeLists.txt" > builtins/builtins.cmake
if [[ $arch == arm64 ]]; then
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

# All Apple silicon has LSE. Target the base architecture here so
# Clang calls the archive helper instead of inlining the instruction.
cpu=()
if [[ $arch == arm64 ]]; then
    cpu=(-mcpu=generic -march=armv8-a+nolse -moutline-atomics)
fi
"$CC" "${cpu[@]}" -arch "$arch" -isysroot "$SDKROOT" -resource-dir "$out" \
    -fprofile-instr-generate -Wl,-adhoc_codesign,-map,half.map "$rtProbe" -o half
# The SDK exports many builtins. Verify which archives satisfied these calls.
grep -Fq 'libclang_rt.osx.a(truncsfbf2.c.o)' half.map
grep -Fq 'libclang_rt.profile_osx.a(InstrProfilingRuntime.cpp.o)' half.map
if [[ $arch == arm64 ]]; then
    grep -Fq 'libclang_rt.osx.a(outline_atomic_ldadd8_4.S.o)' half.map
fi
llvm-otool -l half > commands
grep -q LC_CODE_SIGNATURE commands
LLVM_PROFILE_FILE="$PWD/half.profraw" ./half
test -s half.profraw

# libSystem also exports the half helpers. Select our own definitions
# first and verify that the same caller works with either library.
"$CC" "${cpu[@]}" -arch "$arch" -isysroot "$SDKROOT" -nostdlib \
    "$rtProbe" "$out/lib/darwin/libclang_rt.osx.a" -lSystem \
    -Wl,-adhoc_codesign,-map,archive.map -o archive
grep -Fq 'libclang_rt.osx.a(extendhfsf2.c.o)' archive.map
grep -Fq 'libclang_rt.osx.a(truncsfhf2.c.o)' archive.map
./archive
