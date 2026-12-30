# shellcheck shell=bash
# CMake needs an interpreter for LLVM's generators. Build the standard
# modules into that interpreter so no dynamic extension loader is needed.
set -eu -o pipefail
: "${src:?}" "${out:?}" "${version:?}" "${NIX_BUILD_CORES:?}"
xz -dc "$src" | tar xf -
source_dir="$PWD/Python-$version"
mkdir build
cd build

# Use the requested deployment target and look up optional tools on PATH.
# The Darwin defaults consult the host's Xcode installation. On Intel,
# arch prints i386. Configure distinguishes x86_64 by sizeof(long).
sed -e "s|sw_vers -productVersion|echo $MACOSX_DEPLOYMENT_TARGET|g" \
    -e 's|/usr/bin/arch|uname -p|g' -e 's|/usr/bin/||g' "$source_dir/configure" > configure
"$BASH" configure --srcdir="$source_dir" --prefix="$out" \
    --build=x86_64-apple-darwin --disable-shared --without-static-libpython \
    --without-pkg-config --without-ensurepip --disable-test-modules \
    --without-doc-strings --without-c-locale-coercion

# Reuse the release's source lists, including the multi-file modules.
awk '
    BEGIN {print "*static*"}
    /^#(array|binascii|fcntl|math|mmap|select|unicodedata) / ||
    /^#_(bisect|blake2|contextvars|csv|datetime|heapq|json|md5|opcode|pickle|posixsubprocess|queue|random|sha1|sha256|sha3|sha512|socket|struct|typing) / {
        print substr($0, 2)
    }
' "$source_dir/Modules/Setup" > Modules/Setup.local

# CPython uses __FILE__ in its diagnostics. Shorten those paths for
# the interpreter without changing the flags for extension modules.
make -j"$NIX_BUILD_CORES" CFLAGS_NODIST="-ffile-prefix-map=$source_dir=." pybuilddir.txt

# Python and the Python/ directory may name the same file on macOS.
# Ask Make which suffix it selected on this filesystem.
executable=$(sed -n 's/^BUILDEXE=[[:space:]]*//p' Makefile)
lib="$out/lib/python${version%.*}"
# getpath looks for this directory to locate the platform prefix even
# when every extension is built into the interpreter.
mkdir -p "$lib/lib-dynload" "$out/bin"
cp "python$executable" "$out/bin/python3"
ln -s python3 "$out/bin/python"
# Drop temporary paths from the installed sysconfig data.
for config in "$(cat pybuilddir.txt)"/_sysconfigdata_*.py; do
    sed -e "s|$source_dir|.|g" -e "s|$PWD|.|g" "$config" > "$lib/${config##*/}"
done
(
    cd "$source_dir/Lib"
    find . -type f -name '*.py' ! -path '*/test/*' ! -path '*/tests/*' |
        tar cf - -T - | (cd "$lib" && tar xf -)
)

# Leave the build tree before checking the installed standard library.
cd "$out"
"$out/bin/python3" -I -B - << 'PY'
import json
from pathlib import Path
import struct
import subprocess
import sys
import sysconfig

assert Path(sysconfig.get_path("stdlib")).resolve() == Path(json.__file__).resolve().parents[1]
assert sysconfig.get_platform() == "macosx-10.15-x86_64"
assert struct.calcsize('P') == 8
subprocess.check_call([sys.executable, '-I', '-B', '-c', 'import hashlib, socket'])
print(sys.version)
PY
