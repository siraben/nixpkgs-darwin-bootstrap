{
  mesNyacc,
  nyaccVersion,
  hex2,
  mes-source,
  mes-m2,
  m1,
  m1-split,
  runCommand,
  tinyccMesSrc,
  ...
}:
runCommand "tinycc-mescc-m1-probe" { } ''
  mkdir -p $out/share/darwin-bootstrap

  M1=${m1}/bin/M1 HEX2=${hex2}/bin/hex2 \
    sh ${../../scripts/mescc-tinycc.sh} ${mes-source} ${mesNyacc}/share/nyacc-${nyaccVersion} \
      ${tinyccMesSrc} ${mes-m2}/bin/mes-m2 ${mes-m2}/bin/mescc.scm ${m1-split}/bin/m1-split
  cp tcc.M1 tcc-mescc.stdout tcc-mescc.stderr \
    $out/share/darwin-bootstrap/
''
