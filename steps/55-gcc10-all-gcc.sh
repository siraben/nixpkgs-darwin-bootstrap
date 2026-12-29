#!/bin/sh
# Build the C front end, driver and static arithmetic runtime. Leave
# coverage tools and fixincludes outside this bootstrap.
set -eu
. "$ROOT/scripts/gcc10-env.sh"

test -s "$GCC10_BUILD/Makefile"
gcc10_build_make all-gcc
test -x "$GCC10_BUILD/gcc/cc1"
test -x "$GCC10_BUILD/gcc/xgcc"
"$GCC10_BUILD/gcc/xgcc" -B"$GCC10_BUILD/gcc/" --version

/bin/sh "$ROOT/scripts/gcc10-build-libgcc.sh"
echo "GCC 10 built at $GCC10_BUILD/gcc"
