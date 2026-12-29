{
  darwin,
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
  stdenv,
  ...
}:
let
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
    #!${stdenv.shell}
    set -e
    source ${darwin.signingUtils}
    sign "$1"
    ${darwin.sigtool}/bin/sigtool --file "$1" --identifier "$(basename "$1")" inject
    SIGN
    chmod +x "$out/libexec/sign"
    install -m755 ${../scripts/tinycc/tcc-darwin-cc.sh} "$out/bin/tcc-darwin-cc"
    patchShebangs "$out/bin/tcc-darwin-cc"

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
    (cd driver && sh ${../../scripts/check-tinycc-driver.sh} "$out/bin/tcc-darwin-cc" "$out/libexec/boot-ar")

    cp ${../scripts/tinycc/selftest/hello.c} hello.c
    $out/bin/tcc-darwin-cc hello.c -o hello
    set +e
    ./hello
    status="$?"
    set -e
    test "$status" = 42

    cp ${../scripts/tinycc/selftest/data-reloc.c} data-reloc.c
    $out/bin/tcc-darwin-cc data-reloc.c -o data-reloc
    ./data-reloc

    cp ${../scripts/tinycc/selftest/function-reloc.c} function-reloc.c
    $out/bin/tcc-darwin-cc function-reloc.c -o function-reloc
    ./function-reloc

    cp ${../scripts/tinycc/selftest/string-reloc.c} string-reloc.c
    $out/bin/tcc-darwin-cc string-reloc.c -o string-reloc
    test "$(./string-reloc)" = FIRSTSECOND

    cp ${../scripts/tinycc/selftest/format.c} format.c
    $out/bin/tcc-darwin-cc format.c -o format
    ./format > format.stdout
    cmp format.stdout ${../scripts/tinycc/selftest/format.expected}

    $out/bin/tcc-darwin-cc -c hello.c -o hello.o
    test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = "7f454c46"

    cp tinycc-sysv-libc.o \
      hello.c hello data-reloc.c data-reloc function-reloc.c function-reloc \
      string-reloc.c string-reloc format.c format format.stdout hello.o \
      $out/share/darwin-bootstrap/
  ''
