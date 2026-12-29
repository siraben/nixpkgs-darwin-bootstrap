{
  gcc46Version,
  gcc46-source,
  boot-patch,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-darwin-bootstrap-source" { } ''
  mkdir -p $out
  cp -R ${gcc46-source}/. $out/
  chmod -R u+w $out
  cd $out
  ${boot-patch}/bin/boot-patch -p1 < ${root + "/patches/gcc46-genconditions-tcc-safe.patch"}
  ${boot-patch}/bin/boot-patch -p1 < ${root + "/patches/gcc46-darwin-bootstrap-host.patch"}
  ${boot-patch}/bin/boot-patch -p1 < ${root + "/patches/gcc46-darwin-macho-driver.patch"}
''
