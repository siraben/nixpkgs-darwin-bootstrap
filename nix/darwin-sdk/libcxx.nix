# The Intel stdenv uses SDK 14.4. Its libcxx package separately reads
# three paths from SDK 26.4. Apple’s 26.5 installer contains those same
# files. Check the entire subset against 26.4 before using it.
{ stage1, reader }:
let
  # Both installers share a basename. Give the second one its own store name.
  installer = derivation {
    name = "macOS-26.5.pkg";
    system = "builtin";
    builder = "builtin:fetchurl";
    url = "https://swcdn.apple.com/content/downloads/09/08/047-91568-A_Y1CFZWQCD4/4xekpyz43i26dbp4enxfro8eb1q7wiujh5/CLTools_macOSNMOS_SDK.pkg";
    outputHashAlgo = "sha256";
    outputHashMode = "flat";
    outputHash = "5f044578cd78a3a9b9c965a42d56bad609ee5d252e1d4e6aa7c42fc3f35fee7b";
  };
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-libcxx-headers";
  version = "26.5";
  allowedReferences = [ ];
  preferLocalBuild = true;
  allowSubstitutes = false;
  outputHashMode = "recursive";
  outputHashAlgo = "sha256";
  outputHash = "sha256-e5TSAlFssxVBLvg68jMt7+fpiu4Hy97TJ9GY0TLB9dw=";

  buildCommand = ''
    ${reader}/bin/unpack-sdk ${installer} \
        ./Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk/ sdk
    mkdir -p "$out/usr/include" "$out/usr/lib"
    cp -rd sdk/usr/include/c++ "$out/usr/include/"
    cp sdk/usr/lib/libc++abi.tbd sdk/usr/lib/libc++.1.tbd "$out/usr/lib/"
  '';
}
