# The seed assembles the annotated hex2 linker.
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
    pname = "hex2-0";
    version = "0-unstable-2026-05-27";

    buildPhase = ''
      runHook preBuild
      ${hex0}/bin/hex0 ${root + "/hex0/sources/hex2_AMD64_darwin.hex0"} hex2-darwin
      ${padAndSign "hex2-darwin" 25165824}
      runHook postBuild
    '';

    doCheck = true;
    checkPhase = ''
      runHook preCheck
      cp ${root + "/stage0-posix/fixtures/hex2-labels.hex2"} labels.hex2
      printf 'Hi\n' > expected
      ./hex2-darwin labels.hex2 labels-output
      cmp expected labels-output

      cp ${root + "/stage0-posix/fixtures/hex2-pointer.hex2"} pointer.hex2
      printf '\xfc\xff\xff\xff' > pointer-expected
      ./hex2-darwin pointer.hex2 pointer-output
      cmp pointer-expected pointer-output
      runHook postCheck
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 hex2-darwin $out/bin/hex2-darwin
      install -Dm644 ${root + "/hex0/sources/hex2_AMD64_darwin.hex0"} \
        $out/share/darwin-bootstrap/hex2_AMD64_darwin.hex0
      runHook postInstall
    '';

    meta = {
      description = "Darwin Mach-O hex2 linker, assembled from committed hex0 source via the hex0 seed";
    };
  }
else if hostPlatform.isAarch64 then
  let
    native = import ../stage0 { system = "aarch64-darwin"; };
  in
  runCommand "hex2-aarch64-darwin" { } ''
    install -Dm755 ${native.hex2} "$out/bin/hex2-darwin"
  ''
else
  null
