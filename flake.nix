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
      # Both targets use the Intel seed up through the first Clang.
      # The target selects the Nixpkgs revision for the handoff.
      darwinFor =
        system: seedTag:
        let
          early = {
            nixpkgs = nixpkgs-intel.outPath;
            inherit seedTag;
          };
          intel = import ./nix/darwin-seed-packages.nix early;
          seed =
            if system == "x86_64-darwin" then
              intel
            else
              import ./nix/native/arm64.nix (early // { seed = intel; });
          stages = import ./nix/darwin-stdenv {
            inherit system seed;
            nixpkgs = (nixpkgsFor system).outPath;
          };
        in
        {
          inherit (stages) plan pkgs;
          packages = seed // stages.packages;
        };
      darwin = forAllSystems (system: darwinFor system "");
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
      lib.freshBootstrapFor =
        system: seedTag: self.lib.freshBootstrap seedTag // (darwinFor system seedTag).packages;

      # Compare the stock and seed build graphs without starting builders.
      lib.darwinSeedStages = darwin.x86_64-darwin.plan;
      lib.darwinArmSeedStages = darwin.aarch64-darwin.plan;

      # Recreate the plan the timer used, including any renamed seed.
      lib.darwinSeedPlan =
        system: seedTag: names:
        let
          stages = darwinFor system seedTag;
          packages =
            if seedTag == "" then self.packages.${system} else self.lib.freshBootstrapFor system seedTag;
        in
        stages.plan
        // {
          checkpoints = nixpkgs.lib.genAttrs names (name: packages.${name}.drvPath);
          stage1Check = stages.packages.seed-stage1-check.outPath;
        };

      # Opt in to the final package set without changing the default bootstrap.
      lib.darwinPackages = forAllSystems (system: darwin.${system}.pkgs);

      # A fresh timing run gives hex0 a different store path. Use its
      # seed_tag to build other packages with the same compiler.
      lib.darwinPackagesWithTag = system: seedTag: (darwinFor system seedTag).pkgs;

      # This comparison needs a narrower sandbox than the bootstrap itself.
      lib.darwinHelloCheck =
        system: seedTag:
        import ./nix/darwin-stdenv/hello-without-sh.nix (self.lib.darwinPackagesWithTag system seedTag);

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
        // darwin.${system}.packages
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
