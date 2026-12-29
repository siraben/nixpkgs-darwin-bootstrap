{
  darwin,
  gcc46,
  gnu-hello-hash-comparison,
  hex0,
  raw-syscall-hello,
  raw-syscall-hello-unsigned,
  runCommand,
  tinycc-tools,
  ...
}:
{
  hex0-converts-hex = runCommand "hex0-converts-hex" { } ''
    ${hex0}/bin/hex0 ${./fixtures/checks-input.hex0} output
    test "$(cat output)" = "hello"
    ${hex0}/bin/hex0 ${./hex0/hex0-amd64-darwin.hex0} hex0-self
    cmp ${hex0}/bin/hex0 hex0-self
    mkdir "$out"
  '';

  raw-syscall-hello-runs = runCommand "raw-syscall-hello-runs" { } ''
    test "$(${raw-syscall-hello}/bin/raw-syscall-hello)" = "hello darwin"
    mkdir "$out"
  '';

  xcode-signing-bridge = runCommand "xcode-signing-bridge" { } ''
    source ${darwin.signingUtils}
    cp ${raw-syscall-hello-unsigned}/bin/raw-syscall-hello ./hello
    chmod +w ./hello
    sign ./hello
    test "$(./hello)" = "hello darwin"
    mkdir "$out"
  '';

  # Both stages run their compiled programs before publishing the result.
  tinycc-bootstrap-smoke = tinycc-tools;
  gcc46-bootstrap-smoke = gcc46;
  inherit gnu-hello-hash-comparison;
}
