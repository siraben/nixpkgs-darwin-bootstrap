#!/bin/sh
# Apply the Darwin assembler and bootstrap fixes once. MesCC and all
# subsequent TinyCC generations compile this same source tree.
set -eu

out="$TARGET/tinycc-mes-src"
rm -rf "$out"
mkdir -p "$out"
cp -R "$SOURCES/tinycc/tinycc-bootstrappable/." "$out/"
chmod -R u+w "$out"
cd "$out"
boot-patch -p1 < "$SOURCES/tinycc/tinycc-mes-bootstrap.patch"
# tcc.h includes config.h. All settings come from compiler flags.
: > config.h
