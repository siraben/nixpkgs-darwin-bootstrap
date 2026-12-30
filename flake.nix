{
  description = "Darwin minimal bootstrap (stage0-posix → mes → TinyCC → GCC), nixpkgs-style";

  inputs = {
    # Nixpkgs 26.05 is the last release that still supports Intel Macs.
    nixpkgs-intel.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-intel,
    }:
    let
      systems = [
        "aarch64-darwin"
        "x86_64-darwin"
      ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      nixpkgsFor = system: if system == "x86_64-darwin" then nixpkgs-intel else nixpkgs;
      pkgsFor = system: import (nixpkgsFor system) { inherit system; };
      # Default packages still target Intel. Apple silicon needs Rosetta
      # and extra-platforms = x86_64-darwin for those builds. The native
      # outputs below use their own seed and never pass through pkgsFor.
      chainSystem = system: if system == "aarch64-darwin" then "x86_64-darwin" else system;
      intelSeed = import ./nix/darwin-seed-packages.nix { nixpkgs = nixpkgs-intel.outPath; };
      armSeed = import ./nix/native/arm64.nix {
        nixpkgs = nixpkgs-intel.outPath;
        seed = intelSeed;
      };
      intelStages = import ./nix/darwin-stdenv {
        nixpkgs = nixpkgs-intel.outPath;
        seed = intelSeed;
      };
      armStages = import ./nix/darwin-stdenv {
        system = "aarch64-darwin";
        nixpkgs = nixpkgs.outPath;
        seed = armSeed;
      };
      bootstrapFor =
        system:
        let
          pkgs = pkgsFor (chainSystem system);
        in
        pkgs.callPackage ./nix/packages.nix { };
    in
    {
      # Give a timed Intel run a distinct seed path without changing the
      # source or digest. Every derivation consuming that seed must rebuild.
      lib.freshBootstrap = seedTag: (bootstrapFor "x86_64-darwin").override { inherit seedTag; };

      # Compare the stock and seed build graphs without starting builders.
      lib.darwinSeedStages = intelStages.plan;
      lib.darwinArmSeedStages = armStages.plan;

      packages = forAllSystems (
        system:
        let
          packages = bootstrapFor system;
          native = import ./nix/stage0 { inherit system; };
        in
        removeAttrs packages [
          "tests"
          "override"
          "overrideDerivation"
        ]
        // import ./nix/aliases.nix {
          inherit packages;
          inherit (nixpkgs) lib;
        }
        // {
          default = packages.gcc-latest-strict;
        }
        // nixpkgs.lib.optionalAttrs (system == "x86_64-darwin") (intelSeed // intelStages.packages)
        // nixpkgs.lib.optionalAttrs (system == "aarch64-darwin") (armSeed // armStages.packages)
        // nixpkgs.lib.optionalAttrs (system == "aarch64-darwin") {
          native-hex0 = native.raw;
          native-hex1 = native.hex1;
          native-hex2 = native.hex2;
          native-m0 = native.m0;
          native-catm = native.catm;
          native-macho = native.macho;
          native-cc = native.cc;
          native-m2 = native.m2;
          native-expand-response-params = native.expand-response-params;
          native-return42 = native.return42;
        }
      );

      checks = forAllSystems (
        system:
        (bootstrapFor system).tests
        // nixpkgs.lib.optionalAttrs (system == "aarch64-darwin") {
          native-m2 = (import ./nix/stage0 { inherit system; }).m2;
        }
        // {
          native-wrapper =
            (import ./nix/darwin-stage0.nix {
              inherit system;
              nixpkgs = (nixpkgsFor system).outPath;
            }).smoke;
        }
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          # Maintainer tools live outside the build graph.
          checks = pkgs.mkShellNoCC {
            packages = with pkgs; [
              gitMinimal
              llvmPackages_21.clang-tools
              nixfmt
              python3
              ripgrep
              ruff
              shellcheck
              shfmt
            ];
          };
          default = pkgs.mkShell {
            packages = [
              pkgs.cctools
              pkgs.darwin.sigtool
            ];
          };
        }
      );
    };
}
