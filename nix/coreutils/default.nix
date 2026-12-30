# Coreutils is a sibling of GCC. Both can build directly after Make.
{ system, make }:
let
  host = import ../stage0/host-tools.nix;
  sources = import ../sources.nix;
in
derivation {
  name = "darwin-stage0-coreutils";
  inherit system;
  builder = "/bin/sh";
  args = [ ./build.sh ];
  __impureHostDeps = host.files ++ host.archives ++ host.driver ++ host.coreutils;
  tools = make;
  src = sources.coreutilsTarball;
  makefile = sources.coreutilsMakefile;
  patches = sources.coreutilsPatches;
  darwinPatches = [
    ../patches/coreutils-touch.patch
    ../patches/coreutils-hash-no-float.patch
    ../patches/coreutils-env.patch
  ];
}
