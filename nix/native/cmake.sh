# shellcheck shell=bash
# Build only the command-line generator and its platform descriptions.
# CMake uses its bundled sources for the compression and XML libraries.
set -eu -o pipefail
: "${src:?}" "${out:?}" "${version:?}" "${NIX_BUILD_CORES:?}"
gzip -dc "$src" | tar xf - "cmake-$version"
source_dir="$PWD/cmake-$version"

# Launching an Xcode project is optional. The ApplicationServices
# headers it needs contain Clang block types that GCC cannot parse.
sed -i '/^#  if !TARGET_OS_IPHONE/,/^#  endif/d' \
    "$source_dir/Source/cmGlobalXCodeGenerator.cxx"

# CMake samples memory before projects can request instrumentation.
# KWSys does this via /bin/sh and vm_stat on Darwin. No bootstrap project
# requests samples. Leave the explicit query path alone.
sed -i '/^  } else if (reloadQueriesAfterCommand == LoadQueriesAfter::Yes) {$/,+1d' \
    "$source_dir/Source/cmInstrumentation.cxx"

mkdir build
cd build
"$BASH" "$source_dir/bootstrap" --prefix="$out" --parallel="$NIX_BUILD_CORES" \
    --no-system-libs -- \
    -DBUILD_TESTING=OFF -DCMake_ENABLE_DEBUGGER=OFF -DCMAKE_USE_OPENSSL=OFF \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_FLAGS_RELEASE="$CXXFLAGS -DNDEBUG" \
    -DCMAKE_FIND_USE_CMAKE_SYSTEM_PATH=OFF -DCMAKE_OSX_ARCHITECTURES=x86_64 \
    -DCMAKE_FRAMEWORK_PATH="$SDKROOT/System/Library/Frameworks" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
    -DCMAKE_OSX_SYSROOT="$SDKROOT" -DCMAKE_AR="$AR" -DCMAKE_RANLIB="$RANLIB" \
    -DCMAKE_NM="$NM" -DCMAKE_LINKER="$LD"
make -j"$NIX_BUILD_CORES" cmake

data="$out/share/cmake-${version%.*}"
mkdir -p "$out/bin" "$data"
cp bin/cmake "$out/bin/"
cp -R "$source_dir"/{Modules,Templates} "$data/"
cd "$out"
"$out/bin/cmake" --version
"$out/bin/cmake" -E capabilities | grep -q 'Unix Makefiles'
