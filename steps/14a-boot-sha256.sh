#!/bin/sh
# Verify each archive just before extraction, starting with Mes.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool boot-sha256 -f "$SOURCES/tools/sha256.h" -f "$SOURCES/tools/boot-sha256.c"
