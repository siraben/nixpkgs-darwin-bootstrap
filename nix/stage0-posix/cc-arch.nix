# Patch the segment sizes after hex2 assembles cc_arch.
# The maintainer can regenerate the inputs with nix/scripts/stage0/regen-preported.sh.
{
  padAndSign,
  mkDarwin,
  catm,
  hex2-0,
  m0,
  macho-patcher-early,
  root,
  ...
}:

mkDarwin {
  pname = "cc-arch";
  version = "0-unstable-2026-05-27";

  buildPhase = ''
    runHook preBuild

    cp ${root + "/M2libc/amd64/cc_arch-0-darwin.hex2"} cc_arch-0.hex2

    ${catm}/bin/catm-darwin cc_arch.hex2 \
      ${m0}/share/darwin-bootstrap/MACHO-amd64-lowdata.hex2 \
      cc_arch-0.hex2
    ${hex2-0}/bin/hex2-darwin cc_arch.hex2 cc_arch-darwin
    ${macho-patcher-early}/bin/macho-patcher m2-segments \
      cc_arch-0.hex2 cc_arch-darwin

    ${padAndSign "cc_arch-darwin" 41943040}
    sh ${../../scripts/check-cc-arch.sh} "$PWD/cc_arch-darwin"

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 cc_arch-darwin $out/bin/cc_arch-darwin
    install -Dm644 cc_arch.hex2 $out/share/darwin-bootstrap/cc_arch.hex2
    install -Dm644 cc_arch-0.hex2 $out/share/darwin-bootstrap/cc_arch-0.hex2
    runHook postInstall
  '';

  meta = {
    description = "Darwin Mach-O cc_arch, built from committed body via catm + chain hex2 + macho-patcher-early";
  };
}
