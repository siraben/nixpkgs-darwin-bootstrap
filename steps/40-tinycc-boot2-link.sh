#!/bin/sh
# Link tcc-boot2 and its runtime, both compiled by tcc-boot1.
set -eu

work="$TARGET/work/tinycc-boot2-link"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

tcc-boot1 -c "$SOURCES/bootstrap-c/tinycc-sysv-libc.c" -o tinycc-sysv-libc.o \
    > tinycc-sysv-libc.stdout 2> tinycc-sysv-libc.stderr

elf64-to-m1 --prefix tinycc_sysv_libc_ \
    tinycc-sysv-libc.o tinycc-sysv-libc.M1

elf64-to-m1 --prefix tcc_boot2_ \
    "$TARGET/share/tinycc-boot2-object/tcc-boot2.o" \
    tcc-boot2.M1

cp "$SOURCES/tinycc-fixtures/self-link-candidate-crt1-tcc-sysv.M1" crt1-tcc-sysv.M1


{
    cat crt1-tcc-sysv.M1
    cat "$SOURCES/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
    "$TARGET/bin/m1-split" --code < tcc-boot2.M1
    "$TARGET/bin/m1-split" --code < tinycc-sysv-libc.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    "$TARGET/bin/m1-split" --data < tcc-boot2.M1
    "$TARGET/bin/m1-split" --data < tinycc-sysv-libc.M1
} > tcc-boot2-combined.M1

M1 --architecture amd64 --little-endian \
    -f tcc-boot2-combined.M1 \
    -o tcc-boot2.hex2

hex2 --architecture amd64 --little-endian \
    --base-address 0x1000000 \
    -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
    -f tcc-boot2.hex2 \
    -o tcc-boot2

hex2-data-relocs patch tcc-boot2.hex2 tcc-boot2

dd if=/dev/zero of=tcc-boot2 bs=1 count=1 seek=41943039 conv=notrunc 2>/dev/null || true
chmod +x tcc-boot2
install tcc-boot2 "$TARGET/bin/tcc-boot2"

## Smoke test: -version and -c hello.c
"$TARGET/bin/tcc-boot2" -version > tcc-boot2-version.stdout 2> tcc-boot2-version.stderr
grep -q '0.9.28-darwin-bootstrap' tcc-boot2-version.stdout

cp "$SOURCES/tinycc-fixtures/boot1-link-hello.c" hello.c
"$TARGET/bin/tcc-boot2" -c hello.c -o hello.o > hello-c.stdout 2> hello-c.stderr
test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = "7f454c46"
