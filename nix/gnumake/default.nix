{
  runCommand,
  darwinBuildTools,
  boot-patch,
  gnumakeVersion,
  gnumakeTarball,
  tinycc-darwin-cc,
  ...
}:
runCommand "gnumake-${gnumakeVersion}" { } ''
  ${darwinBuildTools.setup}
  tar -xzf ${gnumakeTarball}
  cd make-${gnumakeVersion}
  sh ${../../scripts/build-gnumake.sh} \
    ${tinycc-darwin-cc}/bin/tcc-darwin-cc ${boot-patch}/bin/boot-patch \
    ${../patches/gnumake-4.4.1-bootstrap.patch} ${./fixtures/default-bootstrap-smoke.mk}
  mkdir -p "$out/bin" "$out/share/darwin-bootstrap"
  install -m755 make "$out/bin/make"
  cp make-*.stdout make-*.stderr serial.out parallel.out direct.out \
    fail.stderr signal.stderr "$out/share/darwin-bootstrap/"
''
