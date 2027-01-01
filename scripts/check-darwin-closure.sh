#!/bin/sh
# Can the installed stdenv compile a program without its build inputs?
set -eu

stdenv=$(nix-store --query --resolve "${1:?expected a stdenv store path or result link}")
drv=$(nix-store --query --deriver "$stdenv")
if [ ! -r "$stdenv/setup" ] || [ ! -r "$drv" ]; then
    echo "Keep the stdenv and its derivation for this check" >&2
    exit 1
fi
shell=$(nix-store --query --binding shell "$drv")
work=$(mktemp -d /private/tmp/check-darwin-closure.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
cd "$work"

# The compiler may execute only programs in the runtime closure.
# It can still read the sources we write here and use macOS libraries.
nix-store --query --requisites "$stdenv" > paths
{
    echo '(version 1)
(allow default)
(define installed (require-any'
    while IFS= read -r path; do
        printf '    (subpath "%s")\n' "$path"
    done < paths
    echo '))
(deny process-exec (require-not installed))
(deny file-read-data
    (require-all (subpath "/nix/store") (require-not installed))
    (subpath "/usr/bin")
    (subpath "/Library/Developer")
    (subpath "/System/Library/Developer")
    (regex #"/Xcode[^/]*[.]app/"))'
} > closure.sb

env -i PATH= HOME="$work" TMPDIR="$work" NIX_BUILD_TOP="$work" NIX_STORE=/nix/store \
    stdenv="$stdenv" out="$work/out" LC_ALL=C \
    /usr/bin/sandbox-exec -f closure.sb "$shell" -e -s -- "$drv" << 'BUILD'
# Check both restrictions before relying on them.
if /usr/bin/true 2>/dev/null || { : < "$1"; } 2>/dev/null; then
    echo "The sandbox admitted a host program or the stdenv derivation" >&2
    exit 1
fi

source "$stdenv/setup"
echo 'int square(int x) { return x * x; }' > square.c
"$CC" -flto -c square.c
"$AR" rcs libsquare.a square.o
cat > main.cc <<'CPP'
#include <cstdio>
#include <stdexcept>
#include <vector>

extern "C" int square(int);

int main()
{
    std::vector<int> v{6};
    try {
        return v.at(1);
    } catch (const std::out_of_range&) {
        std::printf("%d\n", square(v[0]) + v[0]);
    }
}
CPP
"$CXX" -std=c++17 main.cc libsquare.a -o answer
BUILD

/usr/bin/codesign --verify --strict answer
env -i PATH= ./answer > result
printf '42\n' | cmp - result
echo "$stdenv compiled and linked a signed program that printed 42"
