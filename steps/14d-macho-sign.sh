#!/bin/sh
# The first signer comes from the seed-built M2 compiler. The step runner
# can now sign the other Intel executables before Mes starts using them.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

build_m2_tool macho-sign -f "$SOURCES/tools/macho-sign.c"
