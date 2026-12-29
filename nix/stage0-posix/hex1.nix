# The seed assembles the annotated hex1 program, including its Darwin EINTR retry.
{
  padAndSign,
  hex0,
  hostPlatform,
  mkDarwin,
  runCommand,
  root,
  ...
}:

if hostPlatform.isx86_64 then
  mkDarwin {
    pname = "hex1";
    version = "0-unstable-2026-05-27";

    buildPhase = ''
      runHook preBuild
      ${hex0}/bin/hex0 ${root + "/hex0/sources/hex1_AMD64_darwin.hex0"} hex1-darwin
      ${padAndSign "hex1-darwin" 16777216}
      runHook postBuild
    '';

    doCheck = true;
    checkPhase = ''
      runHook preCheck
      cp ${root + "/stage0-posix/fixtures/hex1-input.hex1"} input.hex1
      printf 'Hi\n' > expected
      ./hex1-darwin input.hex1 output
      cmp expected output

      cp ${root + "/stage0-posix/fixtures/hex1-labels.hex1"} labels.hex1
      ./hex1-darwin labels.hex1 labels-output
      cmp expected labels-output

      cp ${root + "/stage0-posix/fixtures/hex1-pointer.hex1"} pointer.hex1
      printf '\xfc\xff\xff\xff' > pointer-expected
      ./hex1-darwin pointer.hex1 pointer-output
      cmp pointer-expected pointer-output
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 hex1-darwin $out/bin/hex1-darwin
      install -Dm644 ${root + "/hex0/sources/hex1_AMD64_darwin.hex0"} \
        $out/share/darwin-bootstrap/hex1_AMD64_darwin.hex0
      runHook postInstall
    '';

    meta = {
      description = "Darwin Mach-O hex1, assembled from committed hex0 source via the hex0 seed";
    };
  }
else if hostPlatform.isAarch64 then
  let
    native = import ../stage0 { system = "aarch64-darwin"; };
  in
  runCommand "hex1-aarch64-darwin" { } ''
    install -Dm755 ${native.hex1} "$out/bin/hex1-darwin"
  ''
else
  null
