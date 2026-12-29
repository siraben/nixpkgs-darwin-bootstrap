{
  darwinBuildTools,
  elf64-to-m1,
  hex2,
  hex2-data-relocs,
  lib,
  m0,
  m1,
  m1-to-hex2,
  m1-split,
  tinycc-boot3-link-candidate,
  runCommand,
  ...
}:
let
  inherit (darwinBuildTools) tools;
  headers = ../bootstrap/headers/tcc-darwin-bootstrap;
  cc = "${tinycc-boot3-link-candidate}/bin/tcc-boot3-candidate";
in
runCommand "tinycc-darwin-cc"
  {
    CRT1 = ./fixtures/boot1-link-crt1-tcc-sysv.M1;
    SYSCALLS = ../bootstrap/tinycc-sysv-syscalls-amd64-darwin.M1;
    LOWDATA = "${m0}/share/darwin-bootstrap/MACHO-amd64-lowdata.hex2";
    PAD_MACHO = ../../scripts/pad-macho.sh;
  }
  ''
    ${darwinBuildTools.setup}
    export PATH=${
      lib.makeBinPath [
        elf64-to-m1
        m1
        m1-split
        hex2
        hex2-data-relocs
      ]
    }:$PATH
    share=$out/share/darwin-bootstrap
    mkdir -p "$out/bin" "$out/libexec" "$out/include/tcc-darwin-bootstrap" "$share"
    cp -R ${headers}/. "$out/include/tcc-darwin-bootstrap/"

    # Make the source symlink to the M2 splitter local to this build.
    cp -R ${../../sources/tools} helper-sources
    chmod u+w helper-sources
    rm helper-sources/m1-split.c
    cp ${../bootstrap/m1-split.c} helper-sources/m1-split.c
    sh ${../../scripts/build-tinycc-tools.sh} ${cc} ${headers} \
      "$PWD/helper-sources" ${../bootstrap/tinycc-sysv-libc.c} ${../../scripts/link-tinycc-m1.sh}
    mkdir initial
    (cd initial && sh ${../../scripts/check-tinycc-tools.sh} "$PWD/../bin" "$LOWDATA")
    mv bin/* "$out/libexec/"
    ln -s ${cc} "$out/libexec/tcc-boot3"
    ln -s ${elf64-to-m1}/bin/elf64-to-m1 "$out/libexec/elf64-to-m1"
    ln -s ${m1-to-hex2}/bin/m1-to-hex2 "$out/libexec/m1-to-hex2"
    ln -s ${hex2}/bin/hex2 "$out/libexec/hex2"
    cp "$PAD_MACHO" "$out/libexec/pad-macho.sh"
    cp "$LOWDATA" "$share/MACHO-amd64-lowdata.hex2"
    cp "$SYSCALLS" "$share/syscalls.M1"
    cp ${../scripts/tinycc/crt1-tcc-sysv.M1} "$share/crt1-tcc-sysv.M1"
    cp libc.M1 "$share/tinycc-sysv-libc.M1"
    cp libc.o tinycc-sysv-libc.o

    cat > "$out/libexec/sign" <<'SIGN'
    #!${tools}/bin/bash
    set -e
    source ${tools}/signing-utils
    sign "$1"
    ${tools}/signing/sigtool --file "$1" --identifier "$(basename "$1")" inject
    SIGN
    chmod +x "$out/libexec/sign"
    install -m755 ${../scripts/tinycc/tcc-darwin-cc.sh} "$out/bin/tcc-darwin-cc"
    substituteInPlace "$out/bin/tcc-darwin-cc" \
      --replace-fail '#!/bin/bash' '#!${tools}/bin/bash'

    # Link compact copies with the same driver they support. Replace a
    # helper only after it has finished linking its successor.
    for tool in boot-ar m1-split select-members ctor-table macho-layout synth-inject; do
      src=$tool
      if [ "$tool" = m1-split ]; then src=m1-split-tcc; fi
      "$out/bin/tcc-darwin-cc" "$PWD/helper-sources/$src.c" -o "$tool"
      mv "$tool" "$out/libexec/$tool"
    done
    mkdir hosted driver
    (cd hosted && sh ${../../scripts/check-m1-split.sh} "$out/libexec/m1-split")
    (cd hosted && sh ${../../scripts/check-tinycc-tools.sh} "$out/libexec" "$LOWDATA")
    (cd driver && sh ${../../scripts/check-tinycc-driver.sh} "$out/bin/tcc-darwin-cc" \
      "$out/libexec/boot-ar" ${../scripts/tinycc/selftest})
    cp tinycc-sysv-libc.o driver/hello.c driver/hello driver/runtime.stdout "$share/"
  ''
