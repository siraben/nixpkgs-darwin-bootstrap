#!/bin/sh
# GCC builds its arithmetic libraries in-tree when it finds these names.
# Keep the same source layout for the shell and Nix builds.
set -eu
test "$#" -eq 6
out=$1
version=$2

unpack() {
    mkdir -p "$1"
    # C and C++ need neither the compiled Go test programs nor
    # the Java classes and jars shipped in GCC 4.6.
    tar -xf "$2" --strip-components=1 -C "$1" \
        --exclude "gcc-$version/libgo" --exclude "gcc-$version/libjava"
    test -x "$1/configure"
}

unpack "$out" "$3"
test ! -e "$out/libgo"
test ! -e "$out/libjava"
test "$(cat "$out/gcc/BASE-VER")" = "$version"
unpack "$out/gmp" "$4"
unpack "$out/mpfr" "$5"
unpack "$out/mpc" "$6"

# MPC 1.4.1 ships a configured header alongside the template. A quoted
# include finds it before the build directory's header, even when our
# compiler has no <complex.h>. Let configure choose the available features.
if [ "$version" != 4.6.4 ]; then
    rm "$out/mpc/src/mpc-impl.h"
fi
