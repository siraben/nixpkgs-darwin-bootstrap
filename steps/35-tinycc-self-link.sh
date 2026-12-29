#!/bin/sh
# Link the first self-compiled TinyCC with the SysV libc compiled by
# the same compiler. Its Mach-O image uses the Darwin syscall stubs.
# The new compiler must print its version with empty stderr.
set -eu

work="$TARGET/work/tinycc-self-link"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

tcc -c "$SOURCES/bootstrap-c/tinycc-sysv-libc.c" -o tinycc-sysv-libc.o \
    > tinycc-sysv-libc.stdout 2> tinycc-sysv-libc.stderr

elf64-to-m1 --prefix tinycc_sysv_libc_ \
    tinycc-sysv-libc.o \
    tinycc-sysv-libc.M1

cp "$SOURCES/tinycc-fixtures/self-link-crt1-tcc-sysv.M1" crt1-tcc-sysv.M1


## Combine: crt1 entry stub, hand-written syscall stubs, then the
## code sections of the converted compiler + libc objects, one
## section boundary, and their data sections.
{
    cat crt1-tcc-sysv.M1
    cat "$SOURCES/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
    "$TARGET/bin/m1-split" --code < "$TARGET/share/tinycc-self-m1/tcc-from-elf.M1"
    "$TARGET/bin/m1-split" --code < tinycc-sysv-libc.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    "$TARGET/bin/m1-split" --data < "$TARGET/share/tinycc-self-m1/tcc-from-elf.M1"
    "$TARGET/bin/m1-split" --data < tinycc-sysv-libc.M1
} > tcc-self-combined.M1

M1 --architecture amd64 --little-endian \
    -f tcc-self-combined.M1 \
    -o tcc-self.hex2

hex2 --architecture amd64 --little-endian \
    --base-address 0x1000000 \
    -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
    -f tcc-self.hex2 \
    -o tcc-self

## First use of the source-driven patcher (step 34): every % and &
## reference site recorded in tcc-self.hex2 is rewritten for the
## split __TEXT/__DATA layout.
hex2-data-relocs patch tcc-self.hex2 tcc-self

## Pad to 0x2800000 (40 MiB), the fixed template's declared extent.
dd if=/dev/zero of=tcc-self bs=1 count=1 seek=41943039 conv=notrunc 2>/dev/null || true
chmod +x tcc-self
install tcc-self "$TARGET/bin/tcc-self"

## Smoke test
"$TARGET/bin/tcc-self" -version > tcc-self-version.stdout 2> tcc-self-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-self-version.stdout
test ! -s tcc-self-version.stderr
