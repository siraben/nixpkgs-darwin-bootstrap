#!/bin/sh
set -eu
: "${src:?}" "${tools:?}" "${out:?}"
export PATH="$tools/bin:/usr/bin:/bin" LC_ALL=C
tar -xf "$src" --strip-components=1
mkdir -p "$out/bin"

# Regenerate the C strings that will appear in every parser.
gawk -f skel2c yaccpar.skel > yaccpar.c
tcc-darwin-cc -DHAVE_MKSTEMP -DHAVE_VSNPRINTF -DYYPATCH="$(cat VERSION)" -I. \
    closure.c error.c graph.c lalr.c lr0.c main.c mkpar.c mstring.c \
    output.c reader.c symtab.c verbose.c warshall.c yaccpar.c \
    -o "$out/bin/byacc"
"$out/bin/byacc" -V
