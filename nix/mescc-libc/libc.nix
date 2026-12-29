{
  mesNyacc,
  nyaccVersion,
  hex2,
  mes-source,
  mes-m2,
  m1,
  m1-split,
  runCommand,
  variant ? "libc",
  ...
}:
runCommand "mescc-${variant}-probe"
  {
    MES_PREFIX = mes-source;
    GUILE_LOAD_PATH = "${mes-source}/module:${mes-source}/mes/module:${mesNyacc}/share/nyacc-${nyaccVersion}/module";
    MES = "${mes-m2}/bin/mes-m2";
    MESCC = "${mes-m2}/bin/mescc.scm";
    M1 = "${m1}/bin/M1";
    HEX2 = "${hex2}/bin/hex2";
    M1_SPLIT = "${m1-split}/bin/m1-split";
  }
  ''
    sh ${../../scripts/build-mescc-libc.sh} ${variant} \
      ${./fixtures + "/${variant}-config.sh"} "$out/share/darwin-bootstrap"
  ''
