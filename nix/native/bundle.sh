# shellcheck shell=bash
# Keep the compiler beside its resource directory. Clang resolves its
# own executable before looking for headers and the Darwin builtins.
set -eu -o pipefail
: "${out:?}" "${tools:?}" "${llvm:?}" "${signer:?}" "${compilerRT:?}" "${runtimes:?}" "${binLinks:?}"
set -- "$llvm"/lib/clang/*
test "$#" = 1
major=${1##*/}
resource=$out/lib/clang/$major
mkdir -p "$out/bin" "$resource"
ln -s "$tools"/bin/* "$signer"/bin/* "$out/bin/"
cp "$llvm/bin/clang-$major" "$out/bin/"
for driver in clang clang++ clang-cpp clang-cl; do
    ln -s "clang-$major" "$out/bin/$driver"
done
ln -s "$llvm/lib/clang/$major/include" "$resource/"
ln -s "$compilerRT/lib" "$resource/"
ln -s "$compilerRT"/lib/{darwin,libclang_rt*} "$llvm"/lib/libLLVM* "$out/lib/"
ln -s "$runtimes"/lib/*.dylib "$out/lib/"
ln -s "$runtimes/include" "$out/"
# shellcheck source=nix/native/bin-links.sh
source "$binLinks"

# Test the installed layout with no compiler from an earlier stage on PATH.
export PATH="$out/bin"
test "$(clang -print-resource-dir)" = "$resource"
cat > client.cc << 'EOF_CXX'
#include <iostream>
int main() { std::cout << "Darwin" << std::endl; }
EOF_CXX
clang++ -isysroot "$SDKROOT" -std=c++17 -L"$out/lib" -MD -MF client.d client.cc -o client
grep -Fq -e "$out/include/c++/v1/iostream" -e "$out/bin/../include/c++/v1/iostream" client.d
otool -L client > libraries
grep -Fq "$runtimes/lib/libc++.1.dylib" libraries
otool -l client > commands
grep -q LC_CODE_SIGNATURE commands
test "$(./client)" = Darwin
