#!/bin/sh
# This TinyCC produces ELF objects. Step 31 will translate them to Mach-O.
set -eu
work="$TARGET/work/tinycc-compile"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

cp "$SOURCES/tinycc-fixtures/hello.c" .
tcc -E hello.c > hello.i
grep -q 'return 42' hello.i
tcc -c hello.c -o hello.o
test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = 7f454c46
