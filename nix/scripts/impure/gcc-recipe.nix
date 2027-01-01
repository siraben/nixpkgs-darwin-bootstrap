# Evaluate the production recipes with a builder that writes their commands
# to a file. Only the execution and the selected local inputs are impure.
{ phase }:
let
  flake = builtins.getFlake (toString ../../..);
  system = "x86_64-darwin";
  pkgs = import flake.inputs.nixpkgs-intel { inherit system; };
  chain = flake.packages.${system};
  inherit (pkgs) lib;
  versions = import ../../sources.nix;

  input =
    name: fallback:
    let
      path = builtins.getEnv name;
    in
    if path == "" then fallback else path;

  writeRecipe =
    name: attrs: commands:
    let
      # Nix enforces these when it builds and registers an output.
      vars = removeAttrs attrs [
        "__impureHostDeps"
        "allowedReferences"
      ];
      export = key: value: "export ${key}=${lib.escapeShellArg value}";
    in
    pkgs.writeText "${name}-recipe" ''
      set -euo pipefail
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList export vars)}
      ${commands}
    '';

  darwinBuildTools = pkgs.callPackage ../darwin/signed-tools.nix { };
  gccTools =
    import ../darwin/gcc-tools.nix {
      inherit darwinBuildTools;
      bootstrap-gnumake = input "MAKE_OUT" chain.bootstrap-gnumake;
      bootstrap-text-tools = input "TEXT_TOOLS_OUT" chain.bootstrap-text-tools;
    }
    + ''
      export MAKE="''${REPLAY_MAKE:-$MAKE}"
      export BOOTSTRAP_MAKE="$MAKE"
    '';
  context = {
    inherit darwinBuildTools gccTools lib;
    inherit (pkgs) apple-sdk;
    boot-patch = chain.boot-patch;
    cctools-ar = input "AR_OUT" chain.cctools-ar;
    root = ../..;
    runCommand = writeRecipe;
  };
  modern = import ../../gcc-modern context;
  hello = import ../../gnu-hello.nix (
    context
    // {
      inherit (pkgs)
        darwin
        gcc
        gcc_latest
        gnumake
        stdenv
        ;
      inherit (versions) gccLatestVersion gnuHelloTarball gnuHelloVersion;
      bootstrap-gnumake = input "MAKE_OUT" chain.bootstrap-gnumake;
      gcc-latest = input "GCC_PREFIX" chain.gcc-latest;
      gcc-latest-strict = input "GCC_PREFIX" chain.gcc-latest-strict;
      runCommand =
        name: attrs: commands:
        writeRecipe name attrs ''
          # The stdenv setup hook normally selects the minimum macOS
          # version. It determines which fixups ld writes into Hello.
          export MACOSX_DEPLOYMENT_TARGET=${pkgs.stdenv.hostPlatform.darwinMinVersion}
          export PATH="${pkgs.coreutils}/bin:$PATH"
          ${commands}
        '';
    }
  );
in
if phase == "hello" then
  hello.gnu-hello-gcc-latest-strict
else if phase == "phase44" then
  import ../../gcc-4.6/cxx.nix (
    context
    // {
      inherit (versions) gcc46Version;
      gcc46-all-gcc = input "ALL_GCC_OUT" chain.gcc46-all-gcc;
      gcc46-macho-libgcc = input "GCC46_OUT" chain.gcc46-macho-libgcc;
      tinycc-darwin-cc = input "TCC_OUT" chain.tinycc-darwin-cc;
    }
  )
else if phase == "phase45" then
  modern {
    label = "gcc10";
    version = versions.gcc10Version;
    source = input "GCC10_SRC_OUT" chain.gcc10-source;
    compiler = input "GCC46_CXX_OUT" chain.gcc46-cxx;
  }
else
  assert phase == "phase46";
  modern {
    label = "gcc-latest";
    version = versions.gccLatestVersion;
    source = input "GCC_LATEST_SRC_OUT" chain.gcc-latest-source;
    compiler = input "GCC10_OUT" chain.gcc10;
  }
