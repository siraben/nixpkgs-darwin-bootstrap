# Try the seed-built response-file reader in Nixpkgs' Darwin bootstrap.
# No patch to the supplied Nixpkgs tree. Only the first package set changes.
{ nixpkgs, seedSystem ? "aarch64-darwin" }:
let
  system = "aarch64-darwin";
  native = import ./stage0 { inherit system seedSystem; };
  helper = native.expand-response-params;
  stdenvStages = args:
    let
      stages = import (nixpkgs + "/pkgs/stdenv") args;
      stage0 = prev:
        let
          stage = (builtins.elemAt stages 1) prev;
          inherit (stage) stdenv;
        in
        assert stdenv.name == "bootstrap-stage0-stdenv-darwin";
        stage // {
          stdenv = stdenv // {
            overrides = self: super:
              (stdenv.overrides self super) // { expand-response-params = helper; };
          };
        };
    in
    [ (builtins.head stages) stage0 ] ++ args.lib.drop 2 stages;

  # Check the tool selected by the first wrapper, including the package
  # it came from. Later stages can still rebuild the upstream program.
  pkgs = import nixpkgs {
    inherit system stdenvStages;
    config = { };
    overlays = [ ];
  };
  first = set:
    if set.stdenv.name == "bootstrap-stage1-stdenv-darwin" then set
    else first set.stdenv.__bootPackages;
  stage1 = first pkgs;
  wrapper = stage1.stdenv.cc;
  selected = wrapper.expand-response-params;
in
assert selected.drvPath == helper.drvPath;
{
  inherit wrapper;
  inherit (pkgs) stdenv;
  expand-response-params = selected;
  # This is an integration test. The compiler, SDK and environment still
  # come from upstream Darwin bootstrap files.
  smoke = stage1.stdenv.mkDerivation {
    name = "darwin-seed-wrapper-test";
    dontUnpack = true;
    dontStrip = true;
    buildPhase = ''
      printf '%s\n' 'int main(void) { return VALUE == 42 ? 0 : 1; }' > "file name.c"
      printf '%s\n' "-DVALUE=42" > flags
      printf '%s\n' '@flags "file name.c" -o answer' > arguments
      ${wrapper}/bin/clang @arguments
      ./answer
    '';
    installPhase = ''
      mkdir -p "$out/bin"
      cp answer "$out/bin/"
    '';
  };
}
