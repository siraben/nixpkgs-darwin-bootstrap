#!/bin/sh
# Build the splitter in time for the first MesCC assembly output.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool m1-split -f "$SOURCES/tools/m1-split.c"
