# The MesCC-built compiler builds tcc-self. Three further generations use
# the same C source, include order and fixed-layout linker as the shell run.
{
  darwin,
  elf64-to-m1,
  hex2,
  hex2-data-relocs,
  lib,
  m0,
  m1,
  m1-split,
  mes-source,
  runCommand,
  tinyccMesSrc,
  tinycc-mescc-link-probe,
  tinycc-self-m1-probe,
  ...
}:
let
  generation =
    name: compiler: reference:
    let
      program = "tcc-${name}";
      object = if name == "self" then "tcc.o" else "${program}.o";
      share = "share/darwin-bootstrap";
      compile = runCommand "tinycc-${name}-object-probe" { } ''
        mkdir -p "$out/${share}"
        sh ${../../scripts/compile-tinycc.sh} ${compiler} ${mes-source} ${tinyccMesSrc} ${object} \
          > ${program}.stdout 2> ${program}.stderr
        test "$(od -An -tx1 -N4 ${object} | tr -d ' \n')" = 7f454c46
        test ! -s ${program}.stdout
        ${lib.optionalString (reference != null) ''
          cmp ${reference.compile}/${share}/tcc-boot2.o ${object}
        ''}
        cp ${object} ${program}.stdout ${program}.stderr "$out/${share}/"
      '';
      link =
        runCommand "tinycc-${name}-link-candidate"
          {
            CRT1 = ./fixtures/boot1-link-crt1-tcc-sysv.M1;
            SYSCALLS = ../bootstrap/tinycc-sysv-syscalls-amd64-darwin.M1;
            LOWDATA = "${m0}/${share}/MACHO-amd64-lowdata.hex2";
            PAD_MACHO = ../../scripts/pad-macho.sh;
          }
          ''
            mkdir -p "$out/bin" "$out/${share}"
            export PATH=${
              lib.makeBinPath [
                m1
                m1-split
                hex2
                hex2-data-relocs
              ]
            }:$PATH
            cp ${../bootstrap/tinycc-sysv-libc.c} tinycc-sysv-libc.c
            ${compiler} -c tinycc-sysv-libc.c -o tinycc-sysv-libc.o \
              > tinycc-sysv-libc.stdout 2> tinycc-sysv-libc.stderr
            ${elf64-to-m1}/bin/elf64-to-m1 --prefix tinycc_sysv_libc_ \
              tinycc-sysv-libc.o tinycc-sysv-libc.M1
            ${
              if name == "self" then
                ''
                  cp ${tinycc-self-m1-probe}/${share}/tcc-from-elf.M1 ${program}.M1
                ''
              else
                ''
                  ${elf64-to-m1}/bin/elf64-to-m1 --prefix tcc_boot_ \
                    ${compile}/${share}/${object} ${program}.M1
                ''
            }
            sh ${../../scripts/link-tinycc-m1.sh} ${program} ${program}.M1 tinycc-sysv-libc.M1

            # Sign under a common name so the identifier cannot mask convergence.
            source ${darwin.signingUtils}
            mv ${program} tcc
            sign tcc
            ./tcc -version > ${program}-version.stdout 2> ${program}-version.stderr
            grep -q '0.9.28-darwin-bootstrap' ${program}-version.stdout
            test ! -s ${program}-version.stderr
            cp ${./fixtures/boot1-link-hello.c} hello.c
            ./tcc -c hello.c -o hello.o > hello-c.stdout 2> hello-c.stderr
            test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = 7f454c46

            ${lib.optionalString (reference != null) ''
              cmp ${reference.link}/${share}/tinycc-sysv-libc.o tinycc-sysv-libc.o
              cmp ${reference.bin} tcc
              cmp ${reference.link}/${share}/hello.o hello.o
              echo "TinyCC boot2 and boot3 match (signed compiler, runtime and test object)"
            ''}
            cp tcc "$out/bin/${program}-candidate"
            cp "$CRT1" "$out/${share}/crt1-tcc-sysv.M1"
            cp tinycc-sysv-libc.* ${program}.* ${program}-combined.M1 ${program}-version.* \
              hello.c hello.o hello-c.* "$out/${share}/"
          '';
    in
    {
      inherit compile link;
      bin = "${link}/bin/${program}-candidate";
    };
  self = generation "self" "${tinycc-mescc-link-probe}/bin/tcc" null;
  boot1 = generation "boot1" self.bin null;
  boot2 = generation "boot2" boot1.bin null;
  boot3 = generation "boot3" boot2.bin boot2;
in
{
  tinycc-self-object-probe = self.compile;
  tinycc-self-link-candidate = self.link;
  tinycc-boot1-object-probe = boot1.compile;
  tinycc-boot1-link-candidate = boot1.link;
  tinycc-boot2-object-probe = boot2.compile;
  tinycc-boot2-link-candidate = boot2.link;
  tinycc-boot3-object-probe = boot3.compile;
  tinycc-boot3-link-candidate = boot3.link;
}
