#!/bin/sh
# GCC writes Darwin assembly. TinyCC can now build the same assembler,
# linker and symbol reader as the Nix bootstrap without an SDK.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"
. "$ROOT/scripts/cctools.sh"
export PATH="$TARGET/bin:/usr/bin:/bin" CC=tcc-darwin-cc
export out="$TARGET/darwin-tools"
work="$TARGET/work/darwin-tools"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

build_assembler() {
    boot_check_digest "$1" "$2" "$TARGET/bin/boot-sha256"
    version=${1##*/cctools-}
    version=${version%.tar.gz}
    src=cctools-cctools-$version
    tar xf "$1" "$src/as" "$src/include" "$src/libstuff"
    cd "$src"
    as="$ROOT/nix/macho/as"
    for patch in seed deployment opcodes headers; do
        boot-patch -p1 < "$as/$patch.patch"
    done
    compat="$as/include" version="$version" /bin/bash -eu "$as/build.sh"
}
boot_cctools build_assembler

# The linker writes its own ad hoc signature. Both tools read Mach-O
# symbols through input.c, so nm sees the same names the linker uses.
cd "$ROOT/nix/macho/ld"
"$CC" -I. -I"$ROOT/sources/tools" main.c response.c input.c resolve.c tbd.c \
    layout.c relocate.c exports.c output.c -o "$out/bin/ld"
"$CC" -I. ../nm.c input.c -o "$out/bin/nm"
