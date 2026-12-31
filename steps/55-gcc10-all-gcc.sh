#!/bin/sh
# Build the C front end and driver. Leave coverage tools and
# fixincludes outside this bootstrap.
set -eu
. "$ROOT/scripts/gcc10-env.sh"

test -s "$GCC10_BUILD/Makefile"
gcc10_build_make all-gcc
# The driver must find its own headers and the bootstrap C headers
# without an explicit sysroot or an installed SDK.
gcc=$GCC10_BUILD/gcc
printf '#include <stddef.h>\n#include <stdio.h>\n' |
    "$gcc/xgcc" -B"$gcc/" -E -x c - > /dev/null

echo "GCC 10 built at $GCC10_BUILD/gcc"
