# Assemble the header and catm body separately before joining them.
# The maintainer can regenerate the inputs with nix/scripts/stage0/regen-preported.sh.
{
  padAndSign,
  mkDarwin,
  hex2-0,
  root,
  ...
}:

mkDarwin {
  pname = "catm";
  version = "0-unstable-2026-05-27";

  buildPhase = ''
    runHook preBuild

    cp ${root + "/M2libc/amd64/catm_AMD64_darwin_body.hex2"} catm_AMD64_darwin_body.hex2

    ${hex2-0}/bin/hex2-darwin \
      ${root + "/tools/templates/MACHO-amd64-catm-header.hex2"} \
      header.bin
    ${hex2-0}/bin/hex2-darwin catm_AMD64_darwin_body.hex2 body.bin
    cat header.bin body.bin > catm-darwin

    ${padAndSign "catm-darwin" 9437184}

    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    printf foo > a
    printf bar > b
    printf foobar > expected
    ./catm-darwin output a b
    cmp expected output
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 catm-darwin $out/bin/catm-darwin
    install -Dm644 catm_AMD64_darwin_body.hex2 $out/share/darwin-bootstrap/catm_AMD64_darwin_body.hex2
    runHook postInstall
  '';

  meta = {
    description = "Darwin Mach-O catm concatenator, built from committed body via chain hex2";
    platforms = [ "x86_64-darwin" ];
  };
}
