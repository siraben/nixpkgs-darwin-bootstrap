#!/bin/sh
# Resolve the data references in TinyCC output before its first self-link.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool hex2-data-relocs -f "$SOURCES/bootstrap-c/hex2-data-relocs.c"
