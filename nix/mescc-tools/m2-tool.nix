# Tools needed before MesCC can build a hosted C compiler.
{
  darwin,
  mkDarwin,
  hex2,
  macho-patcher,
  m0,
  m2,
  m1,
  root,
  stage0Sources,
  ...
}:
{
  pname,
  src,
  checkPhase,
  description,
}:
mkDarwin {
  inherit pname checkPhase;
  doCheck = true;
  buildPhase = ''
    runHook preBuild
    ${m2}/bin/M2-darwin \
      --architecture amd64 \
      -f ${stage0Sources}/M2libc/sys/types.h \
      -f ${stage0Sources}/M2libc/stddef.h \
      -f ${stage0Sources}/M2libc/sys/utsname.h \
      -f ${root + "/M2libc/amd64/Darwin/unistd.c"} \
      -f ${root + "/M2libc/amd64/Darwin/fcntl.c"} \
      -f ${root + "/M2libc/amd64/Darwin/sys/stat.c"} \
      -f ${stage0Sources}/M2libc/fcntl.c \
      -f ${stage0Sources}/M2libc/ctype.c \
      -f ${stage0Sources}/M2libc/stdlib.c \
      -f ${stage0Sources}/M2libc/string.c \
      -f ${stage0Sources}/M2libc/stdarg.h \
      -f ${stage0Sources}/M2libc/stdio.h \
      -f ${stage0Sources}/M2libc/stdio.c \
      -f ${stage0Sources}/M2libc/bootstrappable.c \
      -f ${src} -o ${pname}.M1

    ${m1}/bin/M1 --architecture amd64 --little-endian \
      -f ${root + "/M2libc/amd64/amd64_defs.M1"} \
      -f ${root + "/M2libc/amd64/libc-full-Darwin.M1"} \
      -f ${pname}.M1 -o ${pname}.hex2

    ${hex2}/bin/hex2 --architecture amd64 --little-endian --base-address 0x600000 \
      -f ${m0}/share/darwin-bootstrap/MACHO-amd64-lowdata.hex2 \
      -f ${pname}.hex2 -o ${pname}
    ${macho-patcher}/bin/macho-patcher m2-segments ${pname}.hex2 ${pname}

    dd if=/dev/zero of=${pname} bs=1 count=1 seek="$((0x800000 + 0x2000000 - 1))" conv=notrunc
    chmod +x ${pname}
    source ${darwin.signingUtils}
    sign ${pname}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 ${pname} $out/bin/${pname}
    install -Dm644 ${pname}.M1 $out/share/darwin-bootstrap/${pname}.M1
    runHook postInstall
  '';

  meta = { inherit description; };
}
