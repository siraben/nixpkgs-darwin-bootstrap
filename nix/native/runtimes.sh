# shellcheck shell=bash
# Darwin clients link just -lc++. LLD does not implement the system
# linker's symbol re-export lists, so link libc++abi's objects into
# libc++. Re-export libunwind so a client's cleanup code finds the same
# unwinder as the library that threw the exception.
set -eu -o pipefail
: "${arch:?}" "${out:?}" "${src:?}" "${compilerRT:?}" "${NIX_BUILD_CORES:?}"
export PYTHONDONTWRITEBYTECODE=1

# Clang looks for its builtins and headers under one resource directory.
resource=$PWD/resource
mkdir "$resource"
ln -s "$("$CC" -print-resource-dir)/include" "$resource/"
ln -s "$compilerRT/lib" "$resource/"
# The ABI's diagnostics use __FILE__. Keep the LLVM checkout out of libc++.
export CFLAGS="-resource-dir=$resource -ffile-prefix-map=$src=."
export CXXFLAGS="$CFLAGS -nostdinc++ -nostdlib++"
export ASMFLAGS="$CFLAGS"

# dyld can load Apple's libc++ through libSystem or a framework. Give
# the seed its own namespace so weak locale facets, their IDs and
# vtables all come from the same library.
#
# Drop unused sections when linking the shared libraries. Empty objects
# in libunwind can otherwise give LLD duplicate compact unwind entries
# for _Unwind_RaiseException on arm64.
cmake -S "$src/runtimes" -B build -G 'Unix Makefiles' \
    -DCMAKE_INSTALL_PREFIX="$out" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS_RELEASE="-O1 -g0 -DNDEBUG" -DCMAKE_CXX_FLAGS_RELEASE="-O1 -g0 -DNDEBUG" \
    -DCMAKE_FIND_USE_CMAKE_SYSTEM_PATH=OFF -DCMAKE_OSX_SYSROOT="$SDKROOT" \
    -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_AR="$AR" -DCMAKE_RANLIB="$RANLIB" -DCMAKE_NM="$NM" -DCMAKE_LINKER="$LD" \
    -DCMAKE_ASM_COMPILER="$CC" -DCMAKE_C_COMPILER="$CC" -DCMAKE_CXX_COMPILER="$CXX" \
    -DCMAKE_SHARED_LINKER_FLAGS=-Wl,-dead_strip \
    -DCMAKE_INSTALL_NAME_DIR="$out/lib" -DCMAKE_BUILD_WITH_INSTALL_NAME_DIR=ON \
    -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON -DCMAKE_INSTALL_RPATH="$out/lib" \
    -DPython3_EXECUTABLE="$(type -P python3)" \
    -DLLVM_DEFAULT_TARGET_TRIPLE="$arch"-apple-macos"$MACOSX_DEPLOYMENT_TARGET" \
    -DLLVM_ENABLE_RUNTIMES='libunwind;libcxxabi;libcxx' \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_DOCS=OFF -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=OFF \
    -DLIBUNWIND_ENABLE_STATIC=OFF -DLIBCXXABI_ENABLE_STATIC=OFF -DLIBCXX_ENABLE_STATIC=OFF \
    -DLIBUNWIND_USE_COMPILER_RT=ON -DLIBCXXABI_USE_COMPILER_RT=ON -DLIBCXX_USE_COMPILER_RT=ON \
    '-DLIBCXX_ADDITIONAL_LIBRARIES=-Wl,-reexport_library,$<TARGET_FILE:unwind_shared>' \
    -DLIBCXX_ABI_NAMESPACE=__bootstrap \
    -DLIBCXXABI_USE_LLVM_UNWINDER=ON -DLIBCXX_ENABLE_ABI_LINKER_SCRIPT=OFF \
    -DLIBCXX_STATICALLY_LINK_ABI_IN_SHARED_LIBRARY=ON -DLIBCXX_INSTALL_MODULES=OFF \
    -DLIBCXX_INCLUDE_TESTS=OFF -DLIBCXXABI_INCLUDE_TESTS=OFF -DLIBUNWIND_INCLUDE_TESTS=OFF \
    -DLIBCXX_INCLUDE_BENCHMARKS=OFF -DLIBCXX_INCLUDE_DOCS=OFF

# Populate the build tree in one process. Make still checks each header
# against its source and installs only the files on the upstream list.
cmake -E copy_directory "$src/libcxx/include" build/include/c++/v1
make -C build -j"$NIX_BUILD_CORES" install-unwind install-unwind-headers \
    install-cxxabi-headers install-cxx-headers install-cxx

# Throw across a dylib boundary on a second thread. Each destructor
# appends its digit as the unwinder leaves that frame.
cat > exception.h << 'EOF_CXX'
struct Cleanup
{
    int &order;
    int digit;
    ~Cleanup() { order = order * 10 + digit; }
};

void raise_exception(int &order);
EOF_CXX
cat > exception.cc << 'EOF_CXX'
#include "exception.h"
#include <stdexcept>

void raise_exception(int &order)
{
    Cleanup first{order, 1};
    throw std::runtime_error("darwin");
}
EOF_CXX
cat > client.cc << 'EOF_CXX'
#include "exception.h"
#include <filesystem>
#include <stdexcept>
#include <string>
#include <thread>

[[gnu::noinline]] static void unwind(int &order)
{
    Cleanup second{order, 2};
    raise_exception(order);
}

int main()
{
    int order = 0;
    std::string message;
    std::thread worker([&] {
        try
        {
            unwind(order);
        }
        catch (const std::runtime_error &error)
        {
            message = error.what();
        }
    });
    worker.join();
    return order != 12 || message != "darwin" ||
           !std::filesystem::is_regular_file("client.cc");
}
EOF_CXX
link() {
    "$CXX" -arch "$arch" -isysroot "$SDKROOT" -resource-dir "$resource" -std=c++17 \
        -nostdinc++ -isystem "$out/include/c++/v1" -L"$out/lib" "$@"
}
# The SDK aliases both -lm and -lpthread to libSystem. Select libc++
# first in the library and exercise the driver's default in the client.
link -dynamiclib exception.cc -lc++ -lm -lpthread \
    -install_name "$PWD/libexception.dylib" -o libexception.dylib
link client.cc ./libexception.dylib -o client
for file in "$out"/lib/*.1.dylib libexception.dylib client; do
    llvm-otool -l "$file" > commands
    grep -q LC_CODE_SIGNATURE commands
done
llvm-otool -L client > libraries
grep -Fq "$out/lib/libc++.1.dylib" libraries
llvm-otool -L "$out/lib/libc++.dylib" > libraries
grep -Fq "$out/lib/libunwind.1.dylib" libraries
# A successful catch alone can hide a switch to Apple's unwinder.
llvm-nm -m -u "$out/lib/libc++.1.dylib" > imports
grep -Fq '__Unwind_RaiseException (from libunwind)' imports
for file in client libexception.dylib; do
    llvm-nm -m -u "$file" > imports
    grep -Fq '__Unwind_Resume (from libc++)' imports
done
./client
