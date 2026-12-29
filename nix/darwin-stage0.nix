# Exercise the seed tools in an unmodified Nixpkgs Darwin bootstrap.
# The SDK, Clang and the remaining tools still come from Nixpkgs.
{
  nixpkgs,
  system ? "aarch64-darwin",
  seedSystem ? system,
}:
let
  intel = system == "x86_64-darwin";
  seed = import ./stage0 { inherit system seedSystem; };
  inherit (import ./stage0/programs.nix seed) bootstrap-gnumake bootstrap-text-tools;
  stdenvStages =
    args:
    let
      inherit (args) lib;
      stages = import (nixpkgs + "/pkgs/stdenv") args;
      stage0 =
        prev:
        let
          stage = (builtins.elemAt stages 1) prev;
          inherit (stage) stdenv;
        in
        assert stdenv.name == "bootstrap-stage0-stdenv-darwin";
        stage
        // {
          stdenv = stdenv // {
            overrides =
              self: super:
              stdenv.overrides self super
              // {
                inherit (seed) expand-response-params;
              }
              // lib.optionalAttrs intel { gnumake = bootstrap-gnumake; };
          };
        };
      # The bootstrap compiler brings its own utilities onto PATH.
      # Nixpkgs searches native inputs before initialPath, so put the
      # seed builds before the compiler here.
      stage1 =
        prev:
        let
          stage = (builtins.elemAt stages 2) prev;
        in
        assert stage.stdenv.name == "bootstrap-stage1-stdenv-darwin";
        stage
        // {
          stdenv = stage.stdenv.override (old: {
            extraNativeBuildInputs = [
              prev.gnumake
              bootstrap-text-tools
              seed.coreutils
            ]
            ++ old.extraNativeBuildInputs;
          });
        };
    in
    [
      (builtins.head stages)
      stage0
    ]
    ++ lib.optional intel stage1
    ++ lib.drop (if intel then 3 else 2) stages;

  pkgs = import nixpkgs {
    inherit system stdenvStages;
    config = { };
    overlays = [ ];
  };
  first =
    set:
    if set.stdenv.name == "bootstrap-stage1-stdenv-darwin" then
      set
    else
      first set.stdenv.__bootPackages;
  stage1 = first pkgs;
  wrapper = stage1.stdenv.cc;
  selected = wrapper.expand-response-params;
in
assert selected.drvPath == seed.expand-response-params.drvPath;
{
  inherit wrapper;
  inherit (pkgs) stdenv;
  expand-response-params = selected;
  smoke = stage1.stdenv.mkDerivation {
    name = "darwin-seed-wrapper-test";
    dontUnpack = true;
    dontStrip = true;
    buildPhase = ''
      printf '%s\n' 'int main(void) { return VALUE == 42 ? 0 : 1; }' > "file name.c"
      printf '%s\n' "-DVALUE=42" > flags
      printf '%s\n' '@flags "file name.c" -o answer' > arguments
      ${pkgs.lib.optionalString intel ''
        for tool in ${bootstrap-gnumake}/bin/make \
          ${bootstrap-text-tools}/bin/{awk,gawk,sed,grep,egrep,fgrep,yacc} \
          ${seed.coreutils}/bin/{cp,install,mkdir,rm,tr}; do
          name=''${tool##*/}
          if [ "$(command -v "$name")" != "$tool" ]; then
            echo "expected $tool on PATH" >&2
            type -a "$name" >&2
            exit 1
          fi
        done
      ''}
      printf 'answer:\n\t%s\n' '${wrapper}/bin/clang @arguments' > Makefile
      make
      ./answer
    '';
    installPhase = ''
      mkdir -p "$out/bin"
      cp answer "$out/bin/"
    '';
  };
}
