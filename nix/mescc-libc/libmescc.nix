{ runCommand, ... }@context:
runCommand "mescc-libmescc-probe" (import ./environment.nix context) ''
  sh ${../../scripts/build-libmescc.sh}
  mkdir -p $out/share/darwin-bootstrap
  cp libmescc.M1 m1/globals.M1 m1/syscall-internal.M1 $out/share/darwin-bootstrap/
''
