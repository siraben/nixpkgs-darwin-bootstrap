# Keep Nixpkgs' fixed output names and hashes. Nix can fetch a file
# directly when its hash covers the download. For a tree or an edited
# patch, check the transport bytes and the final result separately.
{ stdenv, xz }:
let
  inherit (import ./sources.nix) pins download;

  # Savannah redirects the two GNU config scripts through a CGI server
  # that can time out. Read the same commit and keep Nixpkgs' file hashes.
  directUrl =
    url:
    let
      config = builtins.match "https://git[.]savannah[.]gnu[.]org/cgit/config[.]git/plain/(config[.][a-z]+)[?]id=([0-9a-f]{40})" url;
    in
    if config != null then
      "https://raw.githubusercontent.com/chipp/gnu-config/${builtins.elemAt config 1}/${builtins.head config}"
    else if url == "https://www.crufty.net/ftp/pub/sjg/bmake-20260313.tar.gz" then
      # The author rotates older releases off the main server.
      "https://cdn.netbsd.org/pub/NetBSD/misc/sjg/bmake-20260313.tar.gz"
    else if
      url
      == "https://web.archive.org/web/20180408044816/https://opensource.apple.com/tarballs/DarwinTools/DarwinTools-1.tar.gz"
    then
      # Nixpkgs archived the original Apple sources under their byte hash.
      "https://tarballs.nixos.org/sha256/0hh4jl590jv3v830p77r3jcrnpndy7p2b8ajai3ldpnx2913jfhp"
    else
      url;

  # Both Nixpkgs revisions take patches from the same Debian release.
  # The Intel version keeps the mail header. The Arm version drops it.
  unzipPatch =
    url:
    builtins.match "https://sources[.]debian[.]org/data/main/u/unzip/6[.]0-31/debian/patches/([-a-z0-9.]+[.]patch)" url;

  # Keep each patch as a separate checked Nixpkgs output.
  unzipPatches = stdenv.mkDerivation {
    name = "darwin-seed-unzip-patches";
    src = (builtins.head (builtins.filter (p: p.format == "unzip") (builtins.attrValues pins))).file;
    allowedReferences = [ ];
    buildCommand = ''
      set -o pipefail
      ${xz}/bin/xz -dc "$src" | tar xf - debian/patches
      mv debian/patches "$out"
    '';
  };

  transform =
    drv: url:
    let
      debian = unzipPatch url;
      pin =
        if debian != null then
          {
            format = "unzip";
            file = "${unzipPatches}/${builtins.head debian}";
          }
        else
          pins.${url} or (throw "unrecorded Darwin source: ${url}");
      archive = pin.format == "tar";
      raw = pin.file;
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
        else if drv.postFetch == "" then
          assert debian != null;
          ''cp ${raw} "$out"''
        else
          ''
            LC_ALL=C gawk -v package=${pin.format} -f ${./patch.awk} ${raw} > "$out"
            test -s "$out"
          '';
    };
in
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
    if drv.postFetch == "" && unzipPatch (builtins.head urls) == null then
      assert drv.outputHashMode == "flat" && !drv.downloadToTemp;
      assert builtins.length drv.nativeBuildInputs == 1;
      download drv.name (directUrl (builtins.head urls)) drv.outputHash // { inherit (drv) urls; }
    else
      assert builtins.length drv.urls == 1;
      transform drv (builtins.head drv.urls);
}
