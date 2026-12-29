#!/bin/sh
# One small link exercises code, a string in data and a call across two
# objects. Darwin must run the result before we try linking TinyCC itself.
set -eu
work="$TARGET/work/tinycc-elf-to-macho"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

for name in main strlen; do
    tcc -c "$SOURCES/tinycc-fixtures/$name.c" -o "$name.o"
    # Object-local labels need distinct names in the combined program.
    elf64-to-m1 --prefix "${name}_" "$name.o" "$name.M1"
done

{
    cat "$SOURCES/tinycc-fixtures/crt1.M1"
    m1-split --merge main.M1 strlen.M1
} > hello.M1
M1 --architecture amd64 --little-endian -f hello.M1 -o hello.hex2
hex2 --architecture amd64 --little-endian --base-address 0x1000000 \
    -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
    -f hello.hex2 -o hello
macho-patcher m2-segments hello.hex2 hello
/bin/sh "$ROOT/scripts/pad-macho.sh" hello 41943040
chmod +x hello

# main returns strlen("bootstrap").
result=0
./hello || result=$?
if [ "$result" != 9 ]; then
    echo "hello returned $result, expected 9" >&2
    exit 1
fi
