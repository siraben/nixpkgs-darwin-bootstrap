#!/bin/sh
# Bootstrap the compiler driver's complete tool set before its first link.
# Work in a fresh directory. The caller supplies a TinyCC, its headers,
# the C sources, runtime, and the fixed-layout link recipe.
set -eu
cc=$1
include=$2
tools=$3
runtime=$4
link=$5
mkdir bin
"$cc" -c "$runtime" -o libc.o
elf64-to-m1 --prefix tinycc_sysv_libc_ libc.o libc.M1
for name in m1-split boot-ar select-members ctor-table macho-layout m1-to-hex2; do
    source="$tools/$name.c"
    if [ "$name" = m1-split ]; then source="$tools/m1-split-tcc.c"; fi
    "$cc" -c -I"$include" -I"$tools" "$source" -o "$name.o"
    elf64-to-m1 --prefix program_ "$name.o" "$name.M1"
    sh "$link" "$name" "$name.M1" libc.M1
    # The next link runs m1-split. The tests run all six tools before
    # installation, so sign each image as soon as it is linked.
    /bin/sh "$ROOT/scripts/sign-bootstrap-tools.sh" "$name"
    mv "$name" "bin/$name"
    if [ "$name" = m1-split ]; then
        # Use buffered I/O for subsequent objects.
        export PATH="$PWD/bin:$PATH"
    fi
done
