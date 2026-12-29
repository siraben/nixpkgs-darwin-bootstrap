#!/bin/sh
# The smallest libc that can initialize stdio, print a line and exit.
set -eu
mkdir -p m1
cp "$1" puts-smoke.c
set --
for source in mes/__init_io mes/eputs mes/oputs mes/globals stdlib/exit \
    darwin/x86_64-mes-mescc/_exit darwin/x86_64-mes-mescc/_write \
    stdlib/puts string/strlen mes/write; do
    set -- "$@" "$MES_PREFIX/lib/$source.c" "m1/${source##*/}.M1"
done
/bin/sh "$MESCC_OBJECTS" "$@" puts-smoke.c puts-smoke.M1

# Hex2 needs one boundary between code and data. The globals object
# consists entirely of data and the exit table starts at a real symbol.
: >libc-mini.code.M1
: >libc-mini.data.M1
for file in m1/*.M1; do
    case "$file" in
        m1/globals.M1)
            cat "$file" >>libc-mini.data.M1
            continue
            ;;
        m1/exit.M1) label=:__call_at_exit ;;
        *) label=:ELF_data ;;
    esac
    "$M1_SPLIT" --code --split-label "$label" <"$file" >>libc-mini.code.M1
    "$M1_SPLIT" --data --split-label "$label" <"$file" >>libc-mini.data.M1
done

# Use the same sections for the library and its first client.
combine() {
    cat libc-mini.code.M1
    if [ "$#" -gt 0 ]; then "$M1_SPLIT" --code <"$1"; fi
    printf ':ELF_data\n:HEX2_data\n'
    cat libc-mini.data.M1
    if [ "$#" -gt 0 ]; then "$M1_SPLIT" --data <"$1"; fi
}
combine >libc-mini.M1
combine puts-smoke.M1 >puts-smoke-combined.M1

# This startup calls __init_io, main and exit in that order.
"$M1" --architecture amd64 --little-endian \
    -f "$MES_PREFIX/lib/m2/x86_64/x86_64_defs.M1" \
    -f "$MES_PREFIX/lib/x86_64-mes/x86_64.M1" \
    -f "$MES_PREFIX/lib/darwin/x86_64-mes-mescc/crt1-libc.M1" \
    -f puts-smoke-combined.M1 -o puts-smoke.hex2
"$HEX2" --architecture amd64 --little-endian --base-address 0x1000000 \
    -f "$MACHO_HEADER" -f puts-smoke.hex2 -o puts-smoke
"$MACHO_PATCHER" m2-segments puts-smoke.hex2 puts-smoke
