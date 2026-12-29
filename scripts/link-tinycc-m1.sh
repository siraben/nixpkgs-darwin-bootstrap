#!/bin/sh
# Fixed-layout x86_64 link for TinyCC and its first support tools. Each
# input is an M1 translation unit with its own :ELF_data boundary.
set -eu
program=$1
shift
# Nix supplies store inputs directly. The shell caller has a source tree.
if [ -n "${SOURCES:-}" ]; then
    CRT1="$SOURCES/tinycc-fixtures/boot1-link-crt1-tcc-sysv.M1"
    SYSCALLS="$SOURCES/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
    LOWDATA="$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
    PAD_MACHO="$ROOT/scripts/pad-macho.sh"
fi
test "$#" -gt 0
{
    cat "$CRT1" "$SYSCALLS"
    for input do m1-split --code < "$input"; done
    printf ':ELF_data\n:HEX2_data\n'
    for input do m1-split --data < "$input"; done
} > "$program-combined.M1"

M1 --architecture amd64 --little-endian \
   -f "$program-combined.M1" -o "$program.hex2"
hex2 --architecture amd64 --little-endian --base-address 0x1000000 \
    -f "$LOWDATA" \
    -f "$program.hex2" -o "$program"
hex2-data-relocs patch "$program.hex2" "$program"
sh "$PAD_MACHO" "$program" 41943040
chmod +x "$program"
