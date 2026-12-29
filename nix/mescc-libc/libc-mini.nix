{
  macho-patcher,
  m0,
  padAndSign,
  runCommand,
  ...
}@context:
let
  env = import ./environment.nix context;
in
runCommand "mescc-libc-mini-probe"
  (
    env
    // {
      MACHO_HEADER = "${m0}/share/darwin-bootstrap/MACHO-amd64-lowdata.hex2";
      MACHO_PATCHER = "${macho-patcher}/bin/macho-patcher";
    }
  )
  ''
    sh ${../../scripts/build-libc-mini.sh} ${./fixtures/libc-mini-puts-smoke.c}
    ${padAndSign "puts-smoke" 41943040}
    ./puts-smoke >puts-smoke.stdout 2>puts-smoke.stderr
    test "$(cat puts-smoke.stdout)" = libc-mini
    test ! -s puts-smoke.stderr

    mkdir -p $out/share/darwin-bootstrap
    cp libc-mini.M1 puts-smoke.M1 puts-smoke-combined.M1 puts-smoke.hex2 \
      puts-smoke.stdout puts-smoke.stderr $out/share/darwin-bootstrap/
  ''
