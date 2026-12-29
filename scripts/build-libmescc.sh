#!/bin/sh
# MesCC lowers system calls to one assembly entry point. Supply its
# code first and put the all-data globals object after the boundary.
set -eu
mkdir -p m1
/bin/sh "$MESCC_OBJECTS" \
    "$MES_PREFIX/lib/mes/globals.c" m1/globals.M1 \
    "$MES_PREFIX/lib/darwin/x86_64-mes-mescc/syscall-internal.c" m1/syscall-internal.M1
{
    "$M1_SPLIT" --code <m1/syscall-internal.M1
    printf ':ELF_data\n:HEX2_data\n'
    cat m1/globals.M1
    "$M1_SPLIT" --data <m1/syscall-internal.M1
} >libmescc.M1

grep -q '^:__raise' libmescc.M1
grep -q '^:__sys_call_internal' libmescc.M1
