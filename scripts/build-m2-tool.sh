#!/bin/sh
# Compile an early helper with the M2-Planet subset and the Darwin M2libc.
# Call with a simple tool name and an absolute C source path.
set -eu
tool=$1
source=$2
case "$tool" in ''|*[!a-z0-9-]*) exit 2 ;; esac

work="$TARGET/work/${tool}"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

src="$SOURCES/stage0-posix"

M2-darwin \
  --architecture amd64 \
  -f "$src/M2libc/sys/types.h" \
  -f "$src/M2libc/stddef.h" \
  -f "$src/M2libc/sys/utsname.h" \
  -f "$src/M2libc/amd64/Darwin/unistd.c" \
  -f "$src/M2libc/amd64/Darwin/fcntl.c" \
  -f "$src/M2libc/amd64/Darwin/sys/stat.c" \
  -f "$src/M2libc/fcntl.c" \
  -f "$src/M2libc/ctype.c" \
  -f "$src/M2libc/stdlib.c" \
  -f "$src/M2libc/string.c" \
  -f "$src/M2libc/stdarg.h" \
  -f "$src/M2libc/stdio.h" \
  -f "$src/M2libc/stdio.c" \
  -f "$src/M2libc/bootstrappable.c" \
  -f "$source" \
  -o "$tool.M1"

M1 \
  --architecture amd64 \
  --little-endian \
  -f "$src/M2libc/amd64/amd64_defs.M1" \
  -f "$src/M2libc/amd64/libc-full-Darwin.M1" \
  -f "$tool.M1" \
  -o "$tool.hex2"

if grep -q 'sub_rdi\|lea_r9\|mov_rdi,rbp\|DWORD\|DEFINE' "$tool.hex2"; then
  echo "${tool} hex2 contains untranslated M1 tokens" >&2
  exit 1
fi

hex2 \
  --architecture amd64 \
  --little-endian \
  --base-address 0x600000 \
  -f "$src/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
  -f "$tool.hex2" \
  -o "$tool"

macho-patcher m2-segments "$tool.hex2" "$tool"
dd if=/dev/zero of="$tool" bs=1 count=1 seek=41943039 conv=notrunc
chmod +x "$tool"
install "$tool" "$TARGET/bin/$tool"
