# The shell downloads only what it uses. Nix also needs the sources
# for Coreutils, GNU patch, the current GCC and GNU Hello.
let
  records =
    file:
    builtins.filter (x: builtins.isString x && x != "") (builtins.split "\n" (builtins.readFile file));
  lines = records ../scripts/tarballs.txt ++ records ./pins.txt;

  # Nix checks the exact upstream bytes. No shell or prebuilt downloader
  # needs to enter the graph before we have a compiler.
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
