#!/bin/sh
# Install a relocatable driver, including every link-time tool, before
# asking it to compile anything. Step 44b then rebuilds the helpers
# with the new driver.
set -eu
out="$TARGET/tcc-darwin-cc-root"
work="$TARGET/work/darwin-cc"
share="$out/share/darwin-bootstrap"
rm -rf "$out" "$work"
mkdir -p "$work" "$out/bin" "$out/libexec" "$out/include/tcc-darwin-bootstrap" "$share"
cp -R "$SOURCES/tcc-darwin/headers/." "$out/include/tcc-darwin-bootstrap/"
cp "$SOURCES/tcc-darwin/crt1-tcc-sysv.M1" "$share/"
cp "$SOURCES/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1" "$share/syscalls.M1"
cp "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" "$share/"
cp "$ROOT/scripts/pad-macho.sh" "$out/libexec/"
install "$ROOT/scripts/sign-bootstrap-tools.sh" "$out/libexec/sign"
for tool in macho-sign tcc-boot3 elf64-to-m1 m1-to-hex2 hex2 boot-ar \
    select-members ctor-table macho-layout; do
    test -x "$TARGET/bin/$tool" || {
        echo "missing driver tool $tool" >&2; exit 1
    }
    ln -s "../../bin/$tool" "$out/libexec/$tool"
done
# Every program gets the same runtime. Split its code and data once,
# then record its symbols so the linker will not select them from an archive.
libc="$TARGET/work/tinycc-tools/libc.o"
"$out/libexec/elf64-to-m1" --prefix tinycc_sysv_libc_ --split \
    "$libc" "$share/libc.code" "$share/libc.data"
"$out/libexec/elf64-to-m1" --symbols "$libc" > "$share/runtime.tsv"
while read -r label _; do
    case "$label" in
        :*) printf 'D\t%s\n' "${label#:}" ;;
    esac
done < "$share/syscalls.M1" >> "$share/runtime.tsv"
install "$SOURCES/tcc-darwin/tcc-darwin-cc.sh" "$out/bin/tcc-darwin-cc"
ln -sf ../tcc-darwin-cc-root/bin/tcc-darwin-cc "$TARGET/bin/tcc-darwin-cc"
# AC_PROG_CC_C_O invokes a literal cc in addition to the selected CC.
ln -sf tcc-darwin-cc "$TARGET/bin/cc"
cd "$work"
/bin/sh "$ROOT/scripts/check-tinycc-driver.sh" "$TARGET/bin/cc" --smoke
