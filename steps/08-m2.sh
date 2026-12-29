#!/bin/sh
# cc_arch reads a single file. Put declarations before use and main last.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin M2-darwin
planet="$SOURCES/stage0-posix/M2-Planet"
catm-darwin M2.c \
    "$amd64/Darwin/bootstrap.c" \
    "$planet/cc.h" \
    "$libc/bootstrappable.c" \
    "$planet/cc_globals.c" \
    "$planet/cc_reader.c" \
    "$planet/cc_strings.c" \
    "$planet/cc_types.c" \
    "$planet/cc_emit.c" \
    "$planet/cc_core.c" \
    "$planet/cc_macro.c" \
    "$planet/cc.c"
cc_arch-darwin M2.c M2-darwin.M1
m2_assemble M0-darwin
m2_link hex2-darwin
