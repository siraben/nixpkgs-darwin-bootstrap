#!/bin/sh
# Recompile M2-Planet with the full runtime before building Mes.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

# Use the sources reconstructed by our first patcher.
/bin/sh "$ROOT/scripts/replay-ports.sh"
export SOURCES="$TARGET/work/ports"
planet="$SOURCES/stage0-posix/M2-Planet"
build_m2_tool M2-Planet \
    -f "$planet/cc.h" \
    -f "$planet/cc_globals.c" \
    -f "$planet/cc_reader.c" \
    -f "$planet/cc_strings.c" \
    -f "$planet/cc_types.c" \
    -f "$planet/cc_emit.c" \
    -f "$planet/cc_core.c" \
    -f "$planet/cc_macro.c" \
    -f "$planet/cc.c"
