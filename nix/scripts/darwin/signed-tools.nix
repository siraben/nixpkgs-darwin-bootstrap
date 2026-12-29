# TinyCC runs its driver once per object. On Rosetta, repeated launches
# of unsigned shell and file utilities cause detached-signature lookups.
# Sign private copies once, starting at the first use of the driver.
{
  runCommand,
  cctools,
  darwin,
}:
let
  tools =
    runCommand "darwin-signed-build-tools"
      {
        __impureHostDeps = import ./orchestration-host-deps.nix;
      }
      ''
        export CODESIGN_ALLOCATE=${cctools}/bin/codesign_allocate
        source ${./prepare-signed-build-tools.sh}
        prepare_signed_cctools ${cctools} ${darwin.sigtool}

        # Nixpkgs embeds absolute paths in the signing functions. A PATH
        # override alone would still run the original tools on every link.
        export PATH="$out/bin:$PATH"
        cp ${darwin.signingUtils} "$out/signing-utils"
        chmod u+w "$out/signing-utils"
        substituteInPlace "$out/signing-utils" \
          --replace-fail ${cctools}/bin/codesign_allocate "$out/cctools/codesign_allocate" \
          --replace-fail ${darwin.sigtool}/bin/codesign "$out/signing/codesign" \
          --replace-fail ${darwin.sigtool}/bin/sigtool "$out/signing/sigtool"
      '';
in
{
  inherit tools;
  setup = ''
    export PATH="${tools}/bin:$PATH"
    export CONFIG_SHELL=${tools}/bin/bash SHELL=${tools}/bin/bash
    export CODESIGN_ALLOCATE=${tools}/cctools/codesign_allocate
  '';
}
