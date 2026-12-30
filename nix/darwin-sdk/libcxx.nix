# Nixpkgs takes libc++ headers and two library stubs from a newer SDK
# than the one used for C. Apple retires installers as updates ship.
# Verify all three paths together against the original SDK.
{
  stage1,
  reader,
  version ? "26.4",
}:
let
  inherit (stage1) seed seedTag;
  releases = {
    "26.4" = {
      sdk = "26.5";
      url = "https://swcdn.apple.com/content/downloads/09/08/047-91568-A_Y1CFZWQCD4/4xekpyz43i26dbp4enxfro8eb1q7wiujh5/CLTools_macOSNMOS_SDK.pkg";
      sha256 = "5f044578cd78a3a9b9c965a42d56bad609ee5d252e1d4e6aa7c42fc3f35fee7b";
      outputHash = "sha256-e5TSAlFssxVBLvg68jMt7+fpiu4Hy97TJ9GY0TLB9dw=";
    };
    "27.0" = {
      sdk = "27.3";
      url = "https://swcdn.apple.com/content/downloads/08/36/142-28105-A_F0FG4R1Z8A/izhlhjech0hbdntjjczgxtbxekul3hbw4l/CLTools_macOSNMOS_SDK.pkg";
      sha256 = "c83c0a30f02c70b1b36bc0b82aa8216ae8e0fb51fd768ce09072d7a1d4b356ec";
      # Restore the two comparator constraints and the stub versions.
      patch = ./libcxx-27.patch;
      outputHash = "sha256-jDsSpJosY8alWhDcD09hPzAuSMf7+9+C/bPsqsYDdRk=";
    };
  };
  source = releases.${version};
  installer = derivation {
    name = "macOS-${source.sdk}.pkg";
    system = "builtin";
    builder = "builtin:fetchurl";
    inherit (source) url;
    outputHashAlgo = "sha256";
    outputHashMode = "flat";
    outputHash = source.sha256;
  };
in
stage1.stdenv.mkDerivation {
  # Fixed outputs keep their store paths when their builders change.
  # A fresh timing run must exercise the new SDK reader and patcher too.
  pname = "darwin-seed-libcxx-headers" + (if seedTag == "" then "" else "-${seedTag}");
  inherit version;
  allowedReferences = [ ];
  preferLocalBuild = true;
  allowSubstitutes = false;
  outputHashMode = "recursive";
  outputHashAlgo = "sha256";
  inherit (source) outputHash;

  buildCommand = ''
    ${reader}/bin/unpack-sdk ${installer} \
        ./Library/Developer/CommandLineTools/SDKs/MacOSX${source.sdk}.sdk/ sdk
    mkdir -p "$out/usr/include" "$out/usr/lib"
    cp -rd sdk/usr/include/c++ "$out/usr/include/"
    cp sdk/usr/lib/libc++abi.tbd sdk/usr/lib/libc++.1.tbd "$out/usr/lib/"
  ''
  + (
    if source ? patch then
      ''
        cd "$out"
        ${seed.tools}/bin/boot-patch -s ${source.patch}
      ''
    else
      ""
  );
}
