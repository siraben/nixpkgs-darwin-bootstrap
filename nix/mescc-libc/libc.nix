{
  mesNyacc,
  nyaccVersion,
  hex2,
  mes-source,
  mescc-libc-probe,
  mes-m2,
  m1,
  m1-split,
  runCommand,
  variant ? "libc",
  ...
}:
let
  base = if variant == "libc" then "" else "${mescc-libc-probe}/share/darwin-bootstrap";
in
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
    export BOOT_MESCC_JOBS="''${NIX_BUILD_CORES:-1}"
    case "$BOOT_MESCC_JOBS" in 0) BOOT_MESCC_JOBS=1 ;; esac
    if [ "$BOOT_MESCC_JOBS" -gt 4 ]; then BOOT_MESCC_JOBS=4; fi
    sh ${../../scripts/build-mescc-libc.sh} ${variant} \
      ${./fixtures/libc-config.sh} "$out/share/darwin-bootstrap" "${base}"
  ''
