#!/bin/sh
# Build the splitter in time for the first MesCC assembly output.
set -eu
/bin/sh "$ROOT/scripts/build-m2-tool.sh" m1-split "$SOURCES/tools/m1-split.c"
cd "$TARGET/work/m1-split"
/bin/sh "$ROOT/scripts/check-m1-split.sh" "$TARGET/bin/m1-split"
