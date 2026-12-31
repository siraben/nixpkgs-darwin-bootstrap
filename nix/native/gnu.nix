# Rebuild the file and text tools for the new machine. For GNU releases,
# take the version, archive hash and local patches from the same Nixpkgs
# revision as the compiler seed. Only the source files cross this boundary.
{
  nixpkgs,
  seed,
  target,
  build,
  bash,
}:
let
  pkgs = import nixpkgs {
    system = target.system;
    config = { };
    overlays = [ ];
  };
  inherit (import ../darwin-stdenv/sources.nix) download;
  gnuSource =
    pkg:
    let
      inherit (pkg.src) name outputHash outputHashMode;
      path = builtins.match "mirror://gnu/(.*)" (builtins.head pkg.src.urls);
    in
    assert outputHashMode == "flat" && path != null;
    download name "https://mirrors.kernel.org/gnu/${builtins.head path}" outputHash;

  package =
    tool: attrs:
    build (
      attrs
      // {
        pname = "darwin-seed-${tool}-${target.darwinArch}";
        inherit tool;
        allowedReferences = [ "out" ] ++ (attrs.allowedReferences or [ ]);
        buildCommand = "${bash}/bin/bash ${./gnu.sh}";
      }
    );
  gnu =
    pkg: attrs:
    package pkg.pname (
      {
        inherit (pkg) version;
        src = gnuSource pkg;
      }
      // attrs
    );
  coreutils = gnu pkgs.coreutils { inherit (pkgs.coreutils) patches; };
in
{
  inherit coreutils;
  diffutils = gnu pkgs.diffutils {
    inherit coreutils;
    allowedReferences = [ coreutils ];
  };
  findutils = gnu pkgs.findutils {
    inherit coreutils;
    patches = [ ./xargs-echo.patch ];
    allowedReferences = [ coreutils ];
  };
  make = package "gnumake" {
    inherit (pkgs.gnumake) version;
    src = (import ../archives.nix)."make-4.4.1.tar.gz";
    # Keep the generated configure script. Supply its C++ default below.
    patches = builtins.filter (
      path: builtins.match "0003-.*" (baseNameOf path) == null
    ) pkgs.gnumake.patches;
  };
  sed = gnu pkgs.gnused { };
  grep = gnu pkgs.gnugrep { };
  gawk = gnu pkgs.gawk { inherit (pkgs.gawk) patches; };
  tar = gnu pkgs.gnutar { };
  gzip = gnu pkgs.gzip { inherit (pkgs.gzip) patches; };
  bzip2 = package "bzip2" {
    inherit (seed.seed-bzip2) src version;
    # Keep the upstream fix. The second patch replaces the Makefile.
    patches = [ (builtins.head pkgs.bzip2.patches) ];
    patchLevel = "0";
  };
  jq = package "jq" { inherit (seed.seed-jq) src version; };
  xz = package "xz" { inherit (seed.seed-xz) src version; };
  patch = package "patch" {
    version = "2.8.1";
    src = (import ../archives.nix)."patch-2.8.1.tar.xz";
  };
}
