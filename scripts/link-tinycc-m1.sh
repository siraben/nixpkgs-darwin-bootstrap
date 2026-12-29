#!/bin/sh
# Fixed-layout x86_64 link for TinyCC and its first support tools. Each
# input is an M1 translation unit with its own :ELF_data boundary.
set -eu
program=$1
shift
test "$#" -gt 0
{
    cat "$SOURCES/tinycc-fixtures/crt1.M1" \
        "$SOURCES/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
    m1-split --merge "$@"
} > "$program-combined.M1"

M1 --architecture amd64 --little-endian \
    -f "$program-combined.M1" -o "$program.hex2"
/bin/sh "$ROOT/scripts/link-hex2.sh" hex2 "$program.hex2" "$program"
