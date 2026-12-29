#!/bin/sh
# Translate the first TinyCC ELF object to M1 and exercise the Darwin
# link path on a standalone fixture.
set -eu

work="$TARGET/work/tinycc-elf-to-macho"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

cp "$SOURCES/tinycc-fixtures/elf-to-macho-hello.c" hello.c

tcc -c hello.c -o hello.o > hello-c.stdout 2> hello-c.stderr
test ! -s hello-c.stdout
test ! -s hello-c.stderr
test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = "7f454c46"

## --prefix namespaces the object's LOCAL symbols (hello_...) so
## labels from different objects cannot collide in a combined link.
elf64-to-m1 --prefix hello_ hello.o hello-object.M1

## Combine: crt1 entry stub first, then the object's code section, a
## single :ELF_data/:HEX2_data boundary, then its data section.
cp "$SOURCES/tinycc-fixtures/elf-to-macho-crt1-tcc-sysv.M1" crt1-tcc-sysv.M1
{
    cat crt1-tcc-sysv.M1
    "$TARGET/bin/m1-split" --code < hello-object.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    "$TARGET/bin/m1-split" --data < hello-object.M1
} > hello-combined.M1

M1 \
  --architecture amd64 \
  --little-endian \
  -f hello-combined.M1 \
  -o hello.hex2

hex2 \
  --architecture amd64 \
  --little-endian \
  --base-address 0x1000000 \
  -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
  -f hello.hex2 \
  -o hello

## Move static data to the __DATA file offset and rewrite the
## RIP-relative disp32s found by opcode scan (lowdata template maps
## __TEXT and __DATA separately).
macho-patcher m2-segments hello.hex2 hello

## Pad the file to 0x2800000 (40 MiB), the extent the fixed template
## declares.
dd if=/dev/zero of=hello bs=1 count=1 seek=41943039 conv=notrunc 2>/dev/null || true
chmod +x hello

set +e
./hello
status="$?"
set -e
if [ "$status" -ne 42 ]; then
    echo "hello returned $status, expected 42" >&2
    exit 1
fi
