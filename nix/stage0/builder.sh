#!/bin/sh
# No stdenv setup, Nixpkgs shell, host compiler or downloaded tool bundle.
set -eu
: "${out:?}" "${inputs:?}" "${steps:?}" "${parents?}" "${archives?}"
export PATH="$out/bin:/usr/bin:/bin" LC_ALL=C
export ROOT="$PWD" SOURCES="$inputs/sources" TARGET="$out"
mkdir -p "$out/bin" "$out/share" "$out/work" tarballs
ln -s "$inputs/scripts" scripts
for archive in $archives; do
    # Store paths have a hash prefix. Archive names have been checked by Nix.
    leaf=${archive##*/}
    ln -s "$archive" "tarballs/${leaf#*-}"
done
if [ -n "$seed" ]; then
    ln -s "$seed" "$out/bin/hex0"
    printf '48 65 6c # comment\n6c 6f 0a\n' >hello.hex0
    hex0 hello.hex0 hello
    printf 'Hello\n' >expected
    cmp expected hello
fi
# Stages may share an ancestor. Never silently prefer one input over
# another if the same relative path resolves to two different files.
inherit_file() {
    if [ -e "$2" ]; then
        test "$1" -ef "$2" || {
            echo "conflicting inputs at $2" >&2; exit 1
        }
    else
        ln -s "$1" "$2"
    fi
}
for parent in $parents; do
    for group in bin share; do
        for file in "$parent/$group"/*; do
            [ -e "$file" ] || continue
            dest="$out/$group/${file##*/}"
            inherit_file "$file" "$dest"
        done
    done
    for tree in mes-source nyacc tinycc-mes-src tcc-darwin-cc-root \
        gcc46-darwin-bootstrap-src gcc46-all-gcc; do
        if [ -d "$parent/$tree" ]; then
            inherit_file "$parent/$tree" "$out/$tree"
        fi
    done
done
export BOOT_GCC46_JOBS="${NIX_BUILD_CORES:-1}"
case "$BOOT_GCC46_JOBS" in 1 | 2) ;; *) BOOT_GCC46_JOBS=2 ;; esac
export BOOT_MESCC_JOBS="${NIX_BUILD_CORES:-1}"
case "$BOOT_MESCC_JOBS" in 1 | 2 | 3 | 4) ;; *) BOOT_MESCC_JOBS=4 ;; esac
export BOOT_SIGN_EXECUTABLES=1
while read -r step outputs; do
    echo "== $step =="
    /bin/sh "$inputs/scripts/run-bootstrap-step.sh" "$inputs/steps/$step" "$outputs" </dev/null
done <<EOF
$steps
EOF
# Keep the generated C++ headers and static libraries used by g++.
# The original GCC extraction and all configure scratch trees can go.
rm -rf "$out/gcc46-source"
if [ -d "$out/work/libstdcxx46" ]; then
    mv "$out/work/libstdcxx46" .
    rm -rf "$out/work"
    mkdir "$out/work"
    mv libstdcxx46 "$out/work/"
else
    rm -rf "$out/work"
fi
