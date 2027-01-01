# shellcheck shell=bash
# CMake needs an interpreter for LLVM's generators. Build the standard
# modules into that interpreter so no dynamic extension loader is needed.
set -eu -o pipefail
: "${src:?}" "${out:?}" "${version:?}" "${NIX_BUILD_CORES:?}"
xz -dc "$src" | tar xf -
source_dir="$PWD/Python-$version"
patch_source "$source_dir"
mkdir -p build/Modules
cd build

# Configure reads Setup.local to generate the Makefile and Modules/config.c.
# Write it first. Make can miss changes made in the same second.
# Reuse the release's source lists, including the multi-file modules.
awk '
    BEGIN {print "*static*"}
    /^#(array|binascii|fcntl|math|mmap|select|unicodedata) / ||
    /^#_(bisect|blake2|contextvars|csv|datetime|heapq|json|md5|opcode|pickle|posixsubprocess|queue|random|sha1|sha256|sha3|sha512|socket|struct|typing) / {
        print substr($0, 2)
    }
' "$source_dir/Modules/Setup" > Modules/Setup.local

# CPython records the path to its sources in VPATH and in diagnostics.
# Give configure a relative name so neither contains the build directory.
"$BASH" "../Python-$version/configure" --prefix="$out" \
    --build=x86_64-apple-darwin --disable-shared --without-static-libpython \
    --without-pkg-config --without-ensurepip --disable-test-modules \
    --without-doc-strings --without-c-locale-coercion

# The interpreter in the build tree needs a prefix for the site module.
# The installed copy finds its libraries relative to bin/python3. Keep
# the output path out of the signed image. Nix rewrites it on a rebuild.
make -j"$NIX_BUILD_CORES" prefix=. exec_prefix=. pybuilddir.txt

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
cd "$out/bin"
"$out/bin/python3" -I -B - << 'PY'
import json
from pathlib import Path
import struct
import subprocess
import sys
import sysconfig

assert Path(sys.prefix) == Path(sys.exec_prefix) == Path.cwd().parent
assert Path(sysconfig.get_path("stdlib")).resolve() == Path(json.__file__).resolve().parents[1]
assert sysconfig.get_platform() == "macosx-10.15-x86_64"
assert struct.calcsize('P') == 8
subprocess.check_call([sys.executable, '-I', '-B', '-c', 'import hashlib, socket'])
print(sys.version)
PY
