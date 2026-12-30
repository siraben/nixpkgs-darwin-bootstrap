# Prepare a bootstrap SDK. Keep the compiler and SDK independent until
# the compiler can target Mach-O. Nothing in this tree belongs on PATH.
{
  nixpkgs,
  stage1,
  source,
}:
let
  inherit (stage1) stdenv;
  seed = import ../stage0 { system = "x86_64-darwin"; };
  apple = nixpkgs + "/pkgs/by-name/ap/apple-sdk";
  asset = file: builtins.path { path = apple + "/${file}"; };
  read = file: builtins.readFile (apple + "/${file}");
  coreRev = "24c87c23664b3ee05dc7a5a87d647ae476a680e4";
  headers = (import ../archives.nix)."${coreRev}.tar.gz";
  sdk = (builtins.fromJSON (read "metadata/versions.json"))."14";
  sdkDir = "Platforms/MacOSX.platform/Developer/SDKs";
  exclusions = builtins.fromJSON (read "metadata/disallowed-packages.json");

  # Expand Nixpkgs' patterns with the seed shell and remove them in one
  # invocation. Only relative names and '*' may enter the command.
  pattern =
    dir: name:
    assert builtins.match "[-a-zA-Z0-9_.*+]+(/[-a-zA-Z0-9_.*+]+)*" name != null;
    assert !(builtins.elem ".." (builtins.split "/" name));
    "${dir}/${name}";
  remove = builtins.concatMap (
    pkg:
    map (pattern "usr/include") (pkg.headers or [ ])
    ++ map (pattern "System/Library/Frameworks") (pkg.frameworks or [ ])
    ++ map (pattern "usr/lib") (pkg.libraries or [ ])
  ) exclusions;
  hook = builtins.toFile "apple-sdk-setup-hook.sh" (
    builtins.replaceStrings [ "@name@" "@sdkVersion@" ] [ "apple-sdk-${sdk.version}" "14 4" ] (
      read "setup-hooks/role.bash" + read "setup-hooks/sdk-hook.sh"
    )
  );
in
assert sdk.version == "14.4";
stdenv.mkDerivation (final: {
  pname = "darwin-seed-apple-sdk";
  version = sdk.version;
  preferLocalBuild = true;
  allowSubstitutes = false;
  allowedReferences = [ "out" ];
  passthru.sdkroot = final.finalPackage + "/${sdkDir}/MacOSX.sdk";

  buildCommand = ''
    gzip -dc ${headers} > headers.tar
    tar xf headers.tar CoreSymbolication-${coreRev}
    core=$PWD/CoreSymbolication-${coreRev}
    cd "$core"
    ${seed.tools}/bin/boot-patch -p1 < ${asset "patches/0001-Add-function-definitions-needed-to-build-zlog-in-sys.patch"}
    ${seed.tools}/bin/boot-patch -p1 < ${asset "patches/0002-Add-CF_EXPORT-To-const-symbols.patch"}

    developer="$out/Platforms/MacOSX.platform/Developer"
    mkdir -p "$developer/Library/Frameworks" "$developer/Library/PrivateFrameworks" \
        "$developer/usr/lib" "$developer/SDKs" "$out/nix-support"
    cd "$developer/SDKs"
    cp -rd ${source} MacOSX14.4.sdk
    ln -s MacOSX14.4.sdk MacOSX14.sdk
    ln -s MacOSX14.4.sdk MacOSX.sdk
    cd MacOSX14.4.sdk
    chmod -R u+w .

    framework=System/Library/PrivateFrameworks/CoreSymbolication.framework
    mkdir -p "$framework/Versions/A/Headers"
    ln -s Versions/Current/Headers "$framework/Headers"
    cp "$core/"*.h "$framework/Versions/A/Headers/"
    rm -rf -- ${builtins.concatStringsSep " " remove}

    source ${./remove-binaries.sh}

    for stub in usr/lib/libSystem.B{,_asan}.tbd; do
        gawk -f ${./filter-stubs.awk} "$stub" > "$stub.new"
        mv "$stub.new" "$stub"
    done
    sed "s|@out@|$out|g" ${hook} > "$out/nix-support/setup-hook"
  '';
})
