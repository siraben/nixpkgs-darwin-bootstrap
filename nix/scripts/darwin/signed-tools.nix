# TinyCC runs its driver once per object. On Rosetta, repeated launches
# of unsigned shell and file utilities cause detached-signature lookups.
# Sign private copies once, starting at the first use of the driver.
{
  runCommand,
  cctools,
  darwin,
  stdenv,
}:
let
  tools =
    runCommand "darwin-signed-build-tools"
      {
        __impureHostDeps = import ./orchestration-host-deps.nix;
      }
      ''
        export CODESIGN_ALLOCATE=${cctools}/bin/codesign_allocate
        source ${./sign-copy.sh}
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

  # Nixpkgs implements Darwin as with Clang's integrated assembler.
  # Keep its argument list. Only the interpreter and executable change
  # to signed copies. Keep clang itself outside the search path.
  target =
    runCommand "darwin-signed-binutils"
      {
        __impureHostDeps = import ./orchestration-host-deps.nix;
      }
      ''
        export PATH="${tools}/bin:$PATH"
        export CODESIGN_ALLOCATE=${tools}/cctools/codesign_allocate
        source ${./sign-copy.sh}
        mkdir -p "$out/bin" "$out/libexec"
        prepare_signed_build_tool bin/ld ${darwin.binutils-unwrapped}/bin/ld
        prepare_signed_build_tool libexec/clang ${stdenv.cc.cc}/bin/clang
        substitute ${darwin.binutils-unwrapped}/bin/as "$out/bin/as" \
          --replace-fail ${stdenv.shell} ${tools}/bin/bash \
          --replace-fail ${stdenv.cc.cc}/bin/clang "$out/libexec/clang"
        chmod +x "$out/bin/as"
      '';

  setup = ''
    export PATH="${tools}/bin:$PATH"
    export CONFIG_SHELL=${tools}/bin/bash SHELL=${tools}/bin/bash
    export CODESIGN_ALLOCATE=${tools}/cctools/codesign_allocate
  '';
}
