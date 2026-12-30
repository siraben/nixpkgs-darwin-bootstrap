# Keep Nixpkgs' fixed output names and hashes. Nix can fetch a file
# directly when its hash covers the download. For a tree or an edited
# patch, check the transport bytes and the final result separately.
{ stdenv }:
let
  lines = builtins.filter (s: builtins.isString s && s != "") (
    builtins.split "\n" (builtins.readFile ./sources.txt)
  );
  parse =
    line:
    let
      m = builtins.match "([0-9a-f]{64})  (tar|cups|locale|sqlite)  (https://[^ ]+)" line;
    in
    assert m != null;
    {
      name = builtins.elemAt m 2;
      value = {
        hash = builtins.head m;
        format = builtins.elemAt m 1;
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

  transform =
    drv: url:
    let
      pin = pins.${url} or (throw "unrecorded Darwin source: ${url}");
      archive = pin.format == "tar";
      raw = download (if archive then "source.tar.gz" else "source.patch") url pin.hash;
    in
    assert drv.outputHashMode == (if archive then "recursive" else "flat");
    stdenv.mkDerivation {
      inherit (drv) name outputHash outputHashMode;
      outputHashAlgo = "sha256";
      preferLocalBuild = true;
      allowSubstitutes = false;
      allowedReferences = [ ];
      buildCommand =
        if archive then
          ''
            # Git adds a global pax comment. Tar 1.12 would extract it as
            # a file. Keep the one source directory and drop its outer name.
            set -o pipefail
            gzip -dc ${raw} | tar --exclude=pax_global_header -xf -
            set -- */
            test "$#" -eq 1
            test -d "$1"
            mv "''${1%/}" "$out"
          ''
        else
          ''
            LC_ALL=C gawk -v package=${pin.format} -f ${./patch.awk} ${raw} > "$out"
            test -s "$out"
          '';
    };
in
assert builtins.length lines == builtins.length (builtins.attrNames pins);
fetch:
fetch
// {
  # Retain resolveUrl and the function argument metadata used by
  # fetchzip and fetchpatch. No original builder enters the new graph.
  __functor =
    _: args:
    let
      drv = fetch args;
      urls = builtins.filter (url: builtins.match "https://.*" url != null) (
        builtins.concatMap fetch.resolveUrl drv.urls
      );
    in
    assert !drv.executable && !drv.showURLs && drv.curlOpts == "" && drv.curlOptsList == [ ];
    assert (drv.netrcPhase or null) == null && urls != [ ];
    if drv.postFetch == "" then
      assert drv.outputHashMode == "flat" && !drv.downloadToTemp;
      assert builtins.length drv.nativeBuildInputs == 1;
      download drv.name (builtins.head urls) drv.outputHash // { inherit (drv) urls; }
    else
      assert builtins.length drv.urls == 1;
      transform drv (builtins.head drv.urls);
}
