# Share the release URLs and hashes with the shell build.
let
  lines = builtins.filter (x: builtins.isString x && x != "") (
    builtins.split "\n" (builtins.readFile ../scripts/tarballs.txt)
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
      value = {
        inherit name;
        url = builtins.elemAt fields 1;
        sha256 = builtins.head fields;
      };
    };
  files = builtins.listToAttrs (map parse lines);
in
assert lines != [ ] && builtins.length lines == builtins.length (builtins.attrNames files);
files
