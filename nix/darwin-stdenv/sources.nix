# Fetch each pinned archive once. The first C tools can unpack these
# same bytes before Nixpkgs has the machinery for recursive hashes.
let
  lines = builtins.filter (s: builtins.isString s && s != "") (
    builtins.concatMap (path: builtins.split "\n" (builtins.readFile path)) [
      ./sources.txt
      ./intel-sources.txt
      ./arm64-sources.txt
    ]
  );
  parse =
    line:
    let
      m = builtins.match "([0-9a-f]{64})  (tar|cups|locale|sqlite|tcl|unzip)  (https://[^ ]+)" line;
      format = builtins.elemAt m 1;
      url = builtins.elemAt m 2;
      name =
        if format == "tar" then
          "source.tar.gz"
        else if format == "unzip" then
          "unzip_6.0-31.debian.tar.xz"
        else
          "source.patch";
    in
    assert m != null;
    {
      name = url;
      value = {
        inherit format;
        file = download name url (builtins.head m);
      };
    };
  pins = builtins.listToAttrs (map parse lines);

  download =
    name: url: hash:
    derivation {
      inherit name url;
      builder = "builtin:fetchurl";
      system = "builtin";
      outputHash = hash;
      outputHashMode = "flat";
      outputHashAlgo = "sha256";
    };
in
assert builtins.length lines == builtins.length (builtins.attrNames pins);
{
  inherit pins download;
}
