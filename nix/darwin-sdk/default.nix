# Reproduce only apple-sdk/common/fetch-sdk.nix. The input is a signed
# installer. The result is the raw SDK before Nixpkgs processes its stubs.
{ nixpkgs, stage1 }:
let
  inherit (stage1) stdenv zlib xz-embedded;
  versions = builtins.fromJSON (
    builtins.readFile (nixpkgs + "/pkgs/by-name/ap/apple-sdk/metadata/versions.json")
  );
  sdk = versions."14";
  installer = (import ../archives.nix)."CLTools_macOSNMOS_SDK.pkg";

  reader = stdenv.mkDerivation {
    name = "darwin-seed-unpack-sdk";
    allowedReferences = [ ];
    buildCommand = ''
      mkdir -p "$out/bin"
      "$CC" -I${zlib}/include -I${xz-embedded}/include \
          ${./unpack.c} ${zlib}/lib/libz.a ${xz-embedded}/lib/libxz.a \
          -o "$out/bin/unpack-sdk"
    '';
  };
in
assert sdk.version == "14.4" && installer.url == builtins.head sdk.urls;
stdenv.mkDerivation {
  name = "darwin-seed-sdk-source-${sdk.version}";

  # Keep a normal, input-addressed output. The reader must run even when
  # the official fixed-output SDK is already in the store. Verify its NAR
  # hash from outside the sandbox before using the result.
  allowSubstitutes = false;
  preferLocalBuild = true;
  allowedReferences = [ ];
  passthru = {
    inherit reader;
    expectedHash = sdk.hash;
  };

  buildCommand = ''
    ${reader}/bin/unpack-sdk ${installer} \
        ./Library/Developer/CommandLineTools/SDKs/MacOSX${sdk.version}.sdk/ "$out"
    test -f "$out/usr/include/stdio.h"
    test -f "$out/usr/lib/libSystem.B.tbd"
    test ! -e "$out/usr/bin"
  '';
}
