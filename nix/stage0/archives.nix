# Use Nix's fixed-output fetcher directly. A Nixpkgs fetcher would pull
# stdenv and its bootstrap binaries into the graph before we have a C compiler.
let
  lines = builtins.filter (x: builtins.isString x && x != "") (
    builtins.split "\n" (builtins.readFile ../../scripts/tarballs.txt)
  );
  parse =
    line:
    let
      fields = builtins.match "([0-9a-f]{64}) +(https://[^ ]+/([a-zA-Z0-9_+.-]+))" line;
      name = builtins.elemAt fields 2;
    in
    assert fields != null && name != "." && name != "..";
    {
      inherit name;
      value = derivation {
        inherit name;
        system = "builtin";
        builder = "builtin:fetchurl";
        url = builtins.elemAt fields 1;
        outputHash = builtins.head fields;
        outputHashMode = "flat";
        outputHashAlgo = "sha256";
      };
    };
  files = builtins.listToAttrs (map parse lines);
in
assert lines != [ ] && builtins.length lines == builtins.length (builtins.attrNames files);
files
