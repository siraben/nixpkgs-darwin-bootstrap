# Keep the version, digest, GCC compatibility patch and outputs from
# Nixpkgs. The early fetcher has no curl or mirror expansion yet.
{ nixpkgs, stdenv }:
let
  lib = import (nixpkgs + "/lib");
  which = import (nixpkgs + "/pkgs/by-name/wh/which/package.nix") {
    inherit lib stdenv;
    directoryListingUpdater = _: null;
    fetchurl =
      { url, hash }:
      assert lib.hasPrefix "mirror://gnu/" url;
      derivation {
        name = baseNameOf url;
        system = "builtin";
        builder = "builtin:fetchurl";
        url = "https://mirrors.kernel.org/gnu/" + lib.removePrefix "mirror://gnu/" url;
        outputHash = hash;
        outputHashMode = "flat";
        outputHashAlgo = "sha256";
      };
  };
in
which.overrideAttrs {
  # Run Autoconf with the seed shell. Preserve timestamps to avoid
  # rebuilding the release's generated files with Automake.
  postPatch = ''
    stamp=$(mktemp)
    for script in configure config.guess config.sub compile depcomp install-sh mdate-sh missing; do
        sed -e "1s|^#! */bin/sh|#!$SHELL|" -e "s|^SHELL = /bin/sh|SHELL = $SHELL|" "$script" > "$stamp"
        touch -r "$script" "$stamp"
        cat "$stamp" > "$script"
        touch -r "$stamp" "$script"
    done
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    test "$("$out/bin/which" cc)" = "$(type -P cc)"
  '';
}
