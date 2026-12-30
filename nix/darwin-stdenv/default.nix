# An evaluation probe. Keep the real Darwin stages and their assertions.
# Asking for drvPath exposes a plan without offering a compiler that
# would still need the missing Clang, runtime and linker.
{ nixpkgs }:
let
  system = "x86_64-darwin";
  args = { inherit nixpkgs; };
  early = import ../darwin-seed.nix args;
  stage1 = import ../darwin-seed-stage1.nix args;
  source = import ../darwin-sdk (args // { inherit stage1; });
  sdk = import ../darwin-sdk/prepare.nix (args // { inherit stage1 source; });
  headers = import ../darwin-sdk/libcxx.nix {
    inherit stage1;
    inherit (source) reader;
  };
  fetch = import ./fetch.nix { inherit (early) stdenv; };

  # Adapt the internal package sets. Changes to the final package set
  # arrive too late to affect the first compiler wrapper.
  stdenvStages =
    upstream:
    let
      stages = import (nixpkgs + "/pkgs/stdenv") upstream;
      adapt =
        makeStage: prev:
        let
          stage = makeStage prev;
          inherit (stage) stdenv;
          first = stdenv.name == "bootstrap-stage0-stdenv-darwin";
          xclang = stdenv.name == "bootstrap-stage-xclang-stdenv-darwin";
        in
        if stdenv.name == "stdenv-darwin" then
          stage
        else
          stage
          // {
            stdenv = stdenv // {
              # Perl and libxcrypt call this directly.
              fetchurlBoot = fetch stdenv.fetchurlBoot;
              overrides =
                self: super:
                let
                  original = stdenv.overrides self super;
                  laterSdk = original.apple-sdk or super.apple-sdk;
                in
                original
                // {
                  fetchurl = fetch original.fetchurl;
                  # Later SDK recipes propagate additional packages. Share
                  # just the raw source so each stage can keep its own hooks.
                  apple-sdk =
                    if first then
                      sdk
                    else
                      assert laterSdk.version == "14.4";
                      laterSdk.overrideAttrs { src = source; };
                }
                // upstream.lib.optionalAttrs first {
                  inherit (stage1) expand-response-params;
                }
                // upstream.lib.optionalAttrs xclang {
                  darwin = original.darwin.overrideScope (
                    _: previous: {
                      libcxx =
                        assert previous.libcxx.version == "21.1.6+apple-sdk-26.4";
                        previous.libcxx.overrideAttrs { src = headers; };
                    }
                  );
                };
            };
          };
    in
    [ (builtins.head stages) ] ++ map adapt (builtins.tail stages);

  describe =
    options:
    let
      packages = import nixpkgs (
        {
          inherit system;
          overlays = [ ];
          config = { };
        }
        // options
      );
      walk =
        pkgs:
        let
          env = pkgs.stdenv;
          first = env.name == "bootstrap-stage0-stdenv-darwin";
        in
        [
          {
            inherit (env) name drvPath;
            compiler = if first then null else env.cc.drvPath;
          }
        ]
        ++ (if first then [ ] else walk env.__bootPackages);
      firstSet = packages.stdenv.__bootPackages;
    in
    assert packages.stdenv.drvPath == firstSet.stdenv.drvPath;
    walk firstSet;
in
{
  stock = describe { };
  experiment = describe {
    inherit stdenvStages;
    config.replaceBootstrapFiles = _: early.bootstrapFiles;
  };
  selected = {
    raw = source.drvPath;
    sdk = sdk.drvPath;
    libcxx = headers.drvPath;
    response = stage1.expand-response-params.drvPath;
  };
}
