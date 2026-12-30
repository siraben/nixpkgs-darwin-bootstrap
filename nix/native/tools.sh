# shellcheck shell=bash
# Package the target builtins with Clang's portable headers. A short
# compiler driver keeps configure probes and build helpers on this target.
set -eu -o pipefail
: "${compilerRT:?}" "${llvm:?}" "${darwinArch:?}" "${SDKROOT:?}"
resource=$PWD/resource
mkdir "$resource" tools
ln -s "$("$llvm/bin/clang" -print-resource-dir)/include" "$resource/"
ln -s "$compilerRT/lib" "$resource/"
cat > tools/cc << EOF
#!$BASH
exec "$llvm/bin/clang" -arch "$darwinArch" -isysroot "$SDKROOT" -resource-dir "$resource" "\$@"
EOF
chmod +x tools/cc
export PATH="$PWD/tools:$PATH" SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
export CC="$PWD/tools/cc" CC_FOR_BUILD="$PWD/tools/cc"
export AR="$llvm/bin/llvm-ar" RANLIB="$llvm/bin/llvm-ranlib" NM="$llvm/bin/llvm-nm"
export LD="$llvm/bin/ld64.lld" CPP="$CC -E"
export CFLAGS="-O1 -g0 -ffile-prefix-map=$PWD=." CFLAGS_FOR_BUILD="-O1 -g0"
