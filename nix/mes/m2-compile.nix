{
  kaem,
  m2-planet,
  mes-source,
  runCommand,
  ...
}:
runCommand "mes-m2-probe" { } ''
  mkdir -p $out/share/darwin-bootstrap

  # The patch in mes-source ends kaem.run after compilation, before ELF linking.
  PATH=${m2-planet}/bin:$PATH \
    srcdest=${mes-source}/ cc_cpu=x86_64 mes_cpu=x86_64 stage0_cpu=amd64 \
    ${kaem}/bin/kaem -f ${mes-source}/kaem.run > mes-m2.stdout 2> mes-m2.stderr || {
      tail -20 mes-m2.stderr >&2
      exit 1
    }
  test -s m2/mes.M1

  cp mes-m2.stdout mes-m2.stderr m2/mes.M1 \
    $out/share/darwin-bootstrap/
''
