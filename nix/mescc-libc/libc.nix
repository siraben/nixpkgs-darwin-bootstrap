{
  mescc-libc-probe,
  runCommand,
  variant ? "libc",
  ...
}@context:
let
  base = if variant == "libc" then "" else "${mescc-libc-probe}/share/darwin-bootstrap";
in
runCommand "mescc-${variant}-probe" (import ./environment.nix context) ''
  sh ${../../scripts/build-mescc-libc.sh} ${variant} \
    ${./fixtures/libc-config.sh} "$out/share/darwin-bootstrap" "${base}"
''
