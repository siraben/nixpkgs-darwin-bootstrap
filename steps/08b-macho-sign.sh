#!/bin/sh
# M0 and the first linker suffice to build the signer. The step runner
# can now sign every Intel tool we have made except the immutable seed.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin macho-sign
m2_compile \
    -f "$SOURCES/tools/sha256.h" \
    -f "$SOURCES/tools/code-directory.h" \
    -f "$SOURCES/tools/macho-sign.c"
m2_assemble M0-darwin full
m2_link hex2-darwin
