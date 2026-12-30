# shellcheck shell=bash
# The first Clang and LLD are ordinary C++ programs built by GCC. Keep
# the two Darwin targets, the SDK reader and the binary tools needed to
# build the runtimes. LLVM's own TableGen programs run during the build.
set -eu -o pipefail
: "${src:?}" "${version:?}" "${out:?}" "${NIX_BUILD_CORES:?}"
export PYTHONDONTWRITEBYTECODE=1
major=${version%%.*}
arch=${arch:-x86_64}

# The seed assembler predates LLVM's optional AVX implementations.
# Only the first linker needs to omit dead stripping.
no_dead_strip=ON
if [[ $arch == arm64 ]]; then
    no_dead_strip=OFF
    : "${compilerRT:?}" "${cxxRuntime:?}"
    # Let the first Clang see one complete runtime for the new architecture.
    # Its builtin headers work on both targets, but each has its own archives.
    resource=$PWD/resource
    mkdir "$resource"
    ln -s "$("$CC" -print-resource-dir)/include" "$resource/"
    ln -s "$compilerRT/lib" "$resource/"
    export CFLAGS="-resource-dir=$resource -arch $arch -ffile-prefix-map=$src=."
    export ASMFLAGS="$CFLAGS"
    export CXXFLAGS="$CFLAGS -nostdinc++ -isystem $cxxRuntime/include/c++/v1"
    export LDFLAGS="-L$cxxRuntime/lib -Wl,-dead_strip"
fi

# CMake's Makefiles start a separate dependency walk for each command
# line target. Give Make one root so TableGen runs once per output.
tools=(llvm-readtapi llvm-ar llvm-libtool-darwin llvm-lipo llvm-nm llvm-objcopy
    llvm-objdump llvm-size llvm-strings llvm-cxxfilt llvm-profdata
    llvm-dwarfdump llvm-symbolizer dsymutil)
cat > seed.cmake << EOF
add_custom_target(darwin-seed)
add_dependencies(darwin-seed clang lld clang-resource-headers ${tools[*]})
EOF

cmake -S "$src/llvm" -B build -G 'Unix Makefiles' \
    -DCMAKE_PROJECT_LLVM_INCLUDE="$PWD/seed.cmake" \
    -DCMAKE_INSTALL_PREFIX="$out" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="-O1 -g0 -DNDEBUG" \
    -DCMAKE_CXX_FLAGS_RELEASE="-O1 -g0 -DNDEBUG" \
    -DCMAKE_FIND_USE_CMAKE_SYSTEM_PATH=OFF -DCMAKE_OSX_SYSROOT="$SDKROOT" \
    -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_AR="$AR" -DCMAKE_RANLIB="$RANLIB" -DCMAKE_NM="$NM" -DCMAKE_LINKER="$LD" \
    -DPython3_EXECUTABLE="$(type -P python3)" \
    -DLLVM_ENABLE_PROJECTS='clang;lld' -DLLVM_TARGETS_TO_BUILD='X86;AArch64' \
    -DLLVM_HOST_TRIPLE="$arch-apple-darwin" -DLLVM_DEFAULT_TARGET_TRIPLE="$arch-apple-darwin" \
    -DLLVM_NO_DEAD_STRIP="$no_dead_strip" -DLLVM_DISABLE_ASSEMBLY_FILES=ON \
    -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_LIBXML2=OFF \
    -DLLVM_ENABLE_LIBEDIT=OFF -DLLVM_ENABLE_FFI=OFF -DLLVM_ENABLE_BINDINGS=OFF \
    -DLLVM_ENABLE_PLUGINS=OFF -DLLVM_ENABLE_THREADS=ON -DLLVM_INCLUDE_UTILS=OFF \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_DOCS=OFF \
    -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_BUILD_TOOLS=OFF -DLLVM_BUILD_UTILS=OFF \
    -DCLANG_ENABLE_STATIC_ANALYZER=OFF -DCLANG_ENABLE_OBJC_REWRITER=OFF \
    -DCLANG_PLUGIN_SUPPORT=OFF -DCLANG_TOOL_LIBCLANG_BUILD=OFF \
    -DCLANG_DEFAULT_LINKER=lld -DCLANG_DEFAULT_CXX_STDLIB=libc++ \
    -DCLANG_DEFAULT_RTLIB=compiler-rt

cd build
make -j"$NIX_BUILD_CORES" darwin-seed

# Use the command name to select each tool's Darwin frontend.
mkdir -p "$out/bin" "$out/lib/clang/$major"
cp "bin/clang-$major" bin/lld "${tools[@]/#/bin/}" "$out/bin/"
cp -R "lib/clang/$major/include" "$out/lib/clang/$major/"
cp lib/libLLVM*.a "$out/lib/"
(
    cd "$out/bin"
    for name in clang clang++ clang-cl clang-cpp; do ln -s "clang-$major" "$name"; done
    ln -s lld ld64.lld
    ln -s llvm-ar llvm-ranlib
    ln -s llvm-objdump llvm-otool
    ln -s llvm-objcopy llvm-strip
    ln -s llvm-objcopy llvm-install-name-tool
    ln -s llvm-symbolizer llvm-addr2line
)

# Link a first program using only the SDK and our new tools. Confirm
# the compiler's default target and the linker's signature before launch.
export PATH="$out/bin:$PATH"
llvm-readtapi --extract --arch="$arch" "$SDKROOT/usr/lib/libSystem.tbd" -o system.tbd
grep -q "$arch-macos" system.tbd
cat > answer.c << 'EOF_C'
#include <stddef.h>
int answer(void) { return 42; }
EOF_C
echo 'int answer(void); int main(void) { return answer() != 42; }' > main.c
clang -isysroot "$SDKROOT" -c answer.c -o answer.o
llvm-ar rcs libanswer.a answer.o
llvm-lipo -archs libanswer.a | grep -Eq "^${arch}[[:space:]]*$"
clang -isysroot "$SDKROOT" -nostdlib main.c libanswer.a -lSystem -o answer
llvm-otool -hv answer > header
grep -iq "$arch" header
llvm-otool -l answer > commands
grep -q LC_CODE_SIGNATURE commands
./answer
