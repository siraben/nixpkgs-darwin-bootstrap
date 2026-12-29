{
  bootstrap-tools,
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

  # Both assemblers count a relative reference from the end of the
  # pointer. A label immediately before it therefore encodes -4.
  early-assemblers = runCommand "early-assemblers" { } ''
    printf ':s\n%%s\n48 69 0a\n' > labels
    printf '\374\377\377\377Hi\n' > expected
    for assembler in hex1 hex2; do
      ${bootstrap-tools}/bin/$assembler-darwin labels "$assembler.out"
      cmp expected "$assembler.out"
    done

    # M0 terminates strings with NUL and copies quoted bytes literally.
    printf ':foo\n"AB"\n\04743 00\047\n' > input.M0
    printf ':foo\n414200\n43 00\n' > expected
    ${bootstrap-tools}/bin/M0-darwin input.M0 output
    cmp expected output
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
