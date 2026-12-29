{
  boot-patch,
  mesDarwinConfigH,
  mesTarball,
  mesVersion,
  mkDarwin,
  root,
  ...
}:
mkDarwin {
  pname = "mes-source";
  version = mesVersion;

  src = mesTarball;

  dontConfigure = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/darwin-bootstrap
    cp -R . $out/
    chmod -R u+w $out
    cp ${mesDarwinConfigH} $out/include/mes/config.h
    cp -R ${root + "/mes-darwin"}/. $out/
    mkdir -p $out/include/arch
    cp $out/include/darwin/x86_64/kernel-stat.h $out/include/arch/kernel-stat.h
    cp $out/include/darwin/x86_64/signal.h $out/include/arch/signal.h
    cp $out/include/darwin/x86_64/syscall.h $out/include/arch/syscall.h
    # Stop before the ELF link, use Darwin syscalls and make the MesCC
    # prefix a runtime input. M2-Planet also needs nested assertion guards.
    ${boot-patch}/bin/boot-patch -d "$out" -p1 < ${../patches/mes-darwin-bootstrap.patch}

    install -Dm644 ${root + "/mes/fixtures/darwin-mes-next.txt"} \
      $out/share/darwin-bootstrap/darwin-mes-next.txt

    test -f $out/kaem.run
    test -f $out/scripts/mescc.scm.in
    test -f $out/lib/darwin/x86_64-mes-m2/crt1.M1
    test -f $out/include/darwin/x86_64/syscall.h
    test -f $out/include/arch/kernel-stat.h
    test -f $out/include/arch/signal.h
    test -f $out/include/arch/syscall.h
    grep -q 'MES_VERSION "${mesVersion}"' $out/include/mes/config.h
    grep -q 'typedef unsigned long uintptr_t' $out/include/mes/config.h

    runHook postInstall
  '';

  meta = {
    description = "Prepared GNU Mes source tree for the Darwin bootstrap path";
  };
}
