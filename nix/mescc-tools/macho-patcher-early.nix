# Build the patcher with M0 before cc_arch and M2 are available.
# The maintainer can regenerate the inputs with nix/scripts/stage0/regen-preported.sh.
{
  padAndSign,
  mkDarwin,
  catm,
  m0,
  hex2-0,
  root,
  ...
}:

mkDarwin {
  pname = "macho-patcher-early";
  version = "0-unstable-2026-05-27";

  buildPhase = ''
    runHook preBuild

    ${catm}/bin/catm-darwin combined.M0 \
      ${root + "/M2libc/amd64/amd64_defs.M1"} \
      ${root + "/M2libc/amd64/amd64_byte_defs.M1"} \
      ${root + "/tools/macho-patcher-m0.M1"}

    ${m0}/bin/M0-darwin combined.M0 combined.hex2

    ## hex2 here takes positional args only; MACHO-amd64.hex2 already encodes
    ## base=0x1000000 inline, so pre-concatenate template + body with catm.
    ${catm}/bin/catm-darwin final.hex2 \
      ${root + "/M2libc/amd64/MACHO-amd64.hex2"} \
      combined.hex2

    ${hex2-0}/bin/hex2-darwin final.hex2 macho-patcher

    ${padAndSign "macho-patcher" 16777216}

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 macho-patcher $out/bin/macho-patcher
    install -Dm644 combined.M0 $out/share/darwin-bootstrap/combined.M0
    install -Dm644 combined.hex2 $out/share/darwin-bootstrap/combined.hex2
    runHook postInstall
  '';

  meta = {
    description = "Darwin Mach-O macho-patcher (m2-segments), assembled via M0 + chain hex2 — breaks the M2-Planet dependency cycle";
  };
}
