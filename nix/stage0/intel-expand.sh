#!/bin/sh
# Build the wrapper helper with M2-Planet before Mes or a host SDK exists.
set -eu
: "${inputs:?}" "${tools:?}" "${src:?}" "${out:?}"
export ROOT="$inputs" SOURCES="$inputs/sources" TARGET="$PWD"
export PATH="$tools/bin:/usr/bin:/bin"
. "$ROOT/scripts/build-m2-tool.sh"

mkdir bin "$out" "$out/bin"
m2_begin expand-response-params
m2_compile_core -f "$src"
m2_assemble M0-darwin
m2_link hex2
macho-sign "$tool" "$out/bin/$tool"

# A failed open leaves its argument intact. Empty arguments survive too.
printf '%s\n' '"one two" @nested @missing' > flags
printf '%s\n' '"" three' > nested
printf '%s\0' 'one two' '' three @missing > expected
"$out/bin/$tool" @flags > actual
cmp expected actual
