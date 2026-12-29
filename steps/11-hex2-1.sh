#!/bin/sh
# M1 can assemble the full runtime. The seed linker still joins the image.
set -eu
. "$ROOT/scripts/build-m2-tool.sh"

m2_begin hex2-1
m2_compile_hex2
m2_assemble M1-0
m2_link hex2-darwin
