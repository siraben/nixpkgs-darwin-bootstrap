# Use Nix's fixed-output fetcher directly. A Nixpkgs fetcher would pull
# stdenv and its bootstrap binaries into the graph before we have a C compiler.
builtins.mapAttrs (
  name: archive:
  derivation {
    inherit name;
    system = "builtin";
    builder = "builtin:fetchurl";
    url = archive.url;
    outputHash = archive.sha256;
    outputHashMode = "flat";
    outputHashAlgo = "sha256";
  }
) (import ../archives.nix)
