#!/bin/sh
# No stdenv setup, Nixpkgs shell, host compiler or downloaded tool bundle.
set -eu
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
    printf '48 65 6c # comment\n6c 6f 0a\n' > hello.hex0
    hex0 hello.hex0 hello
    printf 'Hello\n' > expected
    cmp expected hello
fi
# Stages may share an ancestor. Never silently prefer one input over
# another if the same relative path resolves to two different files.
inherit_file() {
    if [ -e "$2" ]; then
        test "$1" -ef "$2" || { echo "conflicting inputs at $2" >&2; exit 1; }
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
    for tree in mes-source nyacc tinycc-mes-src; do
        if [ -d "$parent/$tree" ]; then
            inherit_file "$parent/$tree" "$out/$tree"
        fi
    done
done
for step in $steps; do
    echo "== $step =="
    /bin/sh "$inputs/steps/$step" </dev/null
done
rm -rf "$out/work"
