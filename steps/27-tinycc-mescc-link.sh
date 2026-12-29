#!/bin/sh
# Link MesCC's tcc.M1 with the extended libc from step 26. The M2-built
# splitter places both code sections before the shared data boundary.
set -eu

mes_source="$TARGET/mes-source"
work="$TARGET/work/tinycc-mescc-link"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

## Split each input at its :ELF_data marker so the combined link has
## exactly one code-to-data transition.
split_m1() {
    input="$1"
    code="$2"
    data="$3"
    "$TARGET/bin/m1-split" --code < "$input" > "$code"
    "$TARGET/bin/m1-split" --data < "$input" > "$data"
}

split_m1 "$TARGET/share/libc-tcc/libc+tcc.M1" libc-tcc.code.M1 libc-tcc.data.M1
split_m1 "$TARGET/share/tinycc-mescc-m1/tcc.M1" tcc.code.M1 tcc.data.M1

{
    cat libc-tcc.code.M1
    cat tcc.code.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    cat libc-tcc.data.M1
    cat tcc.data.M1
} > tcc-combined.M1

## Assemble: instruction-macro defs + mescc runtime macros + Darwin
## crt1 (process entry → main) ahead of the combined program text.
M1 \
  --architecture amd64 \
  --little-endian \
  -f "$mes_source/lib/m2/x86_64/x86_64_defs.M1" \
  -f "$mes_source/lib/x86_64-mes/x86_64.M1" \
  -f "$mes_source/lib/darwin/x86_64-mes-mescc/crt1-libc.M1" \
  -f tcc-combined.M1 \
  -o tcc.hex2

hex2 \
  --architecture amd64 \
  --little-endian \
  --base-address 0x1000000 \
  -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
  -f tcc.hex2 \
  -o tcc

## Darwin's loader maps __TEXT and __DATA as separate segments;
## m2-segments moves the static-data block to the __DATA file offset
## and rewrites the RIP-relative disp32s it finds by opcode scan.
macho-patcher m2-segments tcc.hex2 tcc

## Pad the file to 0x2800000 (40 MiB) so it covers the segment
## extents declared by the fixed Mach-O template's load commands.
dd if=/dev/zero of=tcc bs=1 count=1 seek=41943039 conv=notrunc 2>/dev/null || true
chmod +x tcc
install tcc "$TARGET/bin/tcc"

## Smoke test
"$TARGET/bin/tcc" -version > tcc-version.stdout 2> tcc-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-version.stdout
test ! -s tcc-version.stderr
"$TARGET/bin/tcc" --version > tcc-long-version.stdout 2> tcc-long-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-long-version.stdout
