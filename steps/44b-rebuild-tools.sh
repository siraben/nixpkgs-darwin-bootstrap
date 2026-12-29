#!/bin/sh
# The driver can now link its own helpers. Build replacements in a
# separate directory so the linker never reads a partially written tool.
set -eu
cc="$TARGET/bin/tcc-darwin-cc"
work="$TARGET/work/hosted-tools"
rm -rf "$work"
mkdir -p "$work/check" "$work/include/M2libc"
cd "$work"

# Use the same hex2 source as the M2 build. Expose only its support
# header so standard includes come from the compiler we just built.
src="$SOURCES/stage0-posix"
cp "$src/M2libc/bootstrappable.h" include/M2libc/
"$cc" -Iinclude "$src/M2libc/bootstrappable.c" \
    "$src/mescc-tools/hex2_linker.c" "$src/mescc-tools/hex2_word.c" \
    "$src/mescc-tools/hex2.c" -o hex2
mv -f hex2 "$TARGET/bin/hex2"

for tool in elf64-to-m1 macho-sign boot-ar boot-sha256 m1-split \
    select-members ctor-table macho-layout m1-to-hex2; do
    source="$SOURCES/tools/$tool.c"
    if [ "$tool" = m1-split ]; then source="$SOURCES/tools/m1-split-tcc.c"; fi
    "$cc" "$source" -o "$tool"
    mv -f "$tool" "$TARGET/bin/$tool"
done

cd check
/bin/sh "$ROOT/scripts/check-m1-split.sh" "$TARGET/bin/m1-split"
/bin/sh "$ROOT/scripts/check-tinycc-tools.sh" "$TARGET/bin" \
    "$src/M2libc/amd64/MACHO-amd64-lowdata.hex2"
mkdir driver
cd driver
/bin/sh "$ROOT/scripts/check-tinycc-driver.sh" "$cc" "$TARGET/bin/boot-ar" \
    "$SOURCES/tcc-darwin/selftest"
