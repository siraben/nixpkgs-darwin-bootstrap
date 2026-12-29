# Historical package names select the stage that produces the tool.
# Keep the source of each build in steps/manifest and the actual build
# list in scripts/nix-bootstrap-stages.txt.
{ lib, packages }:
let
  names = stage: aliases: lib.genAttrs aliases (_: stage);
in
names packages.bootstrap-tools [
  "hex1"
  "hex2-0"
  "catm"
  "m0"
  "macho-patcher-early"
  "cc-arch"
  "m2"
  "blood-macho-0"
  "m1-0"
  "hex2-1"
  "m1"
  "hex2"
  "kaem"
  "m1-split"
  "stage0-posix/hex1"
  "stage0-posix/hex2"
  "stage0-posix/catm"
  "stage0-posix/m0"
  "stage0-posix/cc-arch"
  "stage0-posix/m2-planet"
  "stage0-posix/blood-elf-macho"
  "stage0-posix/M1-0"
  "stage0-posix/hex2-1"
  "stage0-posix/M1"
  "stage0-posix/hex2-linker"
  "stage0-posix/kaem"
  "mescc-tools/macho-patcher-early"
]
// names packages.mes [
  "m2-planet"
  "mes-m2-probe"
  "mes-macho-link-probe"
  "mes-m2"
  "mescc-macho-probe"
  "mes/m2-planet"
  "mes/m2-compile"
  "mes/m2-link"
  "mes/m2"
  "mescc-libc/mescc-macho"
]
// names packages.mes-libc [
  "mescc-libc-mini-probe"
  "mescc-libmescc-probe"
  "mescc-libc-probe"
  "mescc-libc/libc-mini"
  "mescc-libc/libmescc"
  "mescc-libc/libc"
]
// names packages.mes-libc-tcc [
  "mescc-libc-tcc-probe"
  "mescc-libc/libc-tcc"
]
// names packages.tinycc-m1 [
  "tinycc-mescc-m1-probe"
  "mescc-libc/tinycc-mescc-m1"
]
// names packages.tinycc [
  "elf64-to-m1"
  "hex2-data-relocs"
  "tinycc-mescc-link-probe"
  "tinycc-compile-probe"
  "tinycc-self-object-probe"
  "tinycc-elf-to-macho-probe"
  "tinycc-self-m1-probe"
  "tinycc-sysv-libc-probe"
  "tinycc-self-link-candidate"
  "tinycc-self-compile-probe"
  "tinycc-boot1-object-probe"
  "tinycc-boot1-link-candidate"
  "tinycc-boot2-object-probe"
  "tinycc-boot2-link-candidate"
  "tinycc-boot3-object-probe"
  "tinycc-boot3-link-candidate"
  "mescc-tools/elf64-to-m1"
  "mescc-tools/hex2-data-relocs"
  "tinycc/mescc-link"
  "tinycc/compile"
  "tinycc/self-object"
  "tinycc/elf-to-macho"
  "tinycc/self-m1"
  "tinycc/sysv-libc"
  "tinycc/self-link"
  "tinycc/self-compile"
  "tinycc/boot1-object"
  "tinycc/boot1-link"
  "tinycc/boot2-object"
  "tinycc/boot2-link"
  "tinycc/boot3-object"
  "tinycc/boot3-link"
]
// names packages.tinycc-tools [
  "m1-to-hex2"
  "mescc-tools/m1-to-hex2"
]
// names packages.bootstrap-gnumake [ "gnumake" ]
// names packages.gcc46 [
  "gcc46-bootstrap"
  "gcc-4.6/bootstrap"
]
// names packages.gcc10 [
  "gcc10-bootstrap"
  "gcc-10/bootstrap"
]
// names packages.gcc-latest [
  "gcc-latest-bootstrap-fast"
  "gcc-latest/bootstrap"
]
// names packages.gcc-latest-strict [
  "gcc-latest-bootstrap"
  "gcc-latest/strict"
]
// names packages.boot-patch [ "mescc-tools/boot-patch" ]
// names packages.macho-patcher [ "mescc-tools/macho-patcher" ]
// names packages.cc-arch-helper [ "mescc-tools/cc-arch-helper" ]
// names packages.mes-source [ "mes/source" ]
// names packages.tinycc-darwin-cc [ "tinycc/darwin-cc" ]
// names packages.bootstrap-gmp [ "bootstrap-deps/gmp" ]
// names packages.bootstrap-mpfr [ "bootstrap-deps/mpfr" ]
// names packages.bootstrap-mpc [ "bootstrap-deps/mpc" ]
// names packages.bootstrap-isl [ "bootstrap-deps/isl" ]
// names packages.coreutils-boot [ "coreutils" ]
// names packages.gcc46-source [ "gcc-4.6/source" ]
// names packages.gcc46-darwin-bootstrap-src [ "gcc-4.6/darwin-bootstrap-src" ]
// names packages.gcc46-all-gcc [ "gcc-4.6/all-gcc" ]
// names packages.gcc46-libgcc [ "gcc-4.6/libgcc" ]
// names packages.gcc46-macho-libgcc [ "gcc-4.6/macho-libgcc" ]
// names packages.gcc46-cxx [ "gcc-4.6/cxx" ]
// names packages.gcc10-source [ "gcc-10/source" ]
// names packages.gcc-latest-source [ "gcc-latest/source" ]
