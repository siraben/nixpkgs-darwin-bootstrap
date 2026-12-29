# Join the low-data header and M0 body with catm, then assemble with hex2.
# The maintainer can regenerate the inputs with nix/scripts/stage0/regen-preported.sh.
{
  padAndSign,
  mkDarwin,
  catm,
  hex2-0,
  root,
  ...
}:

mkDarwin {
  pname = "m0";
  version = "0-unstable-2026-05-27";

  buildPhase = ''
    runHook preBuild

    cp ${root + "/tools/templates/MACHO-amd64-lowdata.hex2"} MACHO-amd64-lowdata.hex2
    cp ${root + "/M2libc/amd64/M0_AMD64_darwin_body.hex2"} M0_AMD64_darwin_body.hex2

    ${catm}/bin/catm-darwin M0-darwin.hex2 \
      MACHO-amd64-lowdata.hex2 \
      M0_AMD64_darwin_body.hex2
    ${hex2-0}/bin/hex2-darwin M0-darwin.hex2 M0-darwin

    ${padAndSign "M0-darwin" 41943040}

    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    cp ${root + "/stage0-posix/fixtures/m0-smoke.M1"} smoke.M1
    cp ${root + "/stage0-posix/fixtures/m0-expected"} expected
    ./M0-darwin smoke.M1 smoke.hex2
    cmp expected smoke.hex2
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 M0-darwin $out/bin/M0-darwin
    install -Dm644 M0-darwin.hex2 $out/share/darwin-bootstrap/M0-darwin.hex2
    install -Dm644 M0_AMD64_darwin_body.hex2 $out/share/darwin-bootstrap/M0_AMD64_darwin_body.hex2
    ## Downstream phases (cc-arch, blood-elf-macho, M1, hex2-1, M2, tinycc/*)
    ## read the MACHO template from $out/share to catm in front of their .hex2
    ## bodies, so keep it shipped here.
    install -Dm644 MACHO-amd64-lowdata.hex2 \
      $out/share/darwin-bootstrap/MACHO-amd64-lowdata.hex2
    runHook postInstall
  '';

  meta = {
    description = "Darwin Mach-O M0 assembler, built from committed M0 body via catm + chain hex2";
  };
}
