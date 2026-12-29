# Package the raw seed output for consumers that already have stdenv.
# The raw derivation alone is independent of the nixpkgs bootstrap tools.
{
  hostPlatform,
  lib,
  root,
  stdenv,
  supportedSystems,
  tests,
}:

let
  seedArch = if hostPlatform.isx86_64 then "amd64" else "aarch64";
  seedName = "hex0-${seedArch}-darwin";
  hex0-raw = import ./hex0-raw.nix { inherit (hostPlatform) system; };
in

stdenv.mkDerivation {
  pname = "hex0";
  version = "0-unstable-2026-05-27";

  src = builtins.path {
    path = ../hex0;
    name = "hex0";
    filter = path: _: builtins.elem (baseNameOf path) [
      "${seedName}.hex0"
      "${seedName}.S"
      "README.md"
    ];
  };
  strictDeps = true;
  dontStrip = true;

  buildPhase = ''
    runHook preBuild

    ## Take the seed-built hex0 verbatim (no compilation here).
    install -m755 ${hex0-raw} hex0
    ./hex0 hex0-${seedArch}-darwin.hex0 hex0-self
    cmp hex0 hex0-self

    cp ${root + "/stage0-posix/fixtures/hex0-smoke.hex0"} smoke.hex0
    ./hex0 smoke.hex0 smoke.out
    printf 'Hello\n' > smoke.expected
    cmp smoke.expected smoke.out
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 hex0 $out/bin/hex0
    install -Dm644 hex0-${seedArch}-darwin.hex0 $out/share/darwin-bootstrap/hex0-${seedArch}-darwin.hex0
    install -Dm644 hex0-${seedArch}-darwin.S    $out/share/darwin-bootstrap/hex0-${seedArch}-darwin.S
    install -Dm644 README.md              $out/share/darwin-bootstrap/README.hex0.md
    runHook postInstall
  '';

  meta = {
    description = "Darwin hex0 assembler packaged from the self-assembled seed";
    teams = [ lib.teams.minimal-bootstrap ];
    platforms = supportedSystems;
  };

  passthru = {
    inherit hex0-raw;
    tests = {
      converts-hex = tests.hex0-converts-hex;
    };
  };
}
