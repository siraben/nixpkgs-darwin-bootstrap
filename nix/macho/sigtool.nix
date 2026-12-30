# Before OpenSSL and C++11, implement the two commands that Nixpkgs
# signingUtils uses for thin Darwin executables, libraries and bundles.
{ nixpkgs, stage1 }:
let
  signingUtils = builtins.toFile "signing-utils.sh" (
    builtins.readFile (nixpkgs + "/pkgs/os-specific/darwin/by-name/si/signingUtils/utils.sh")
  );
in
stage1.stdenv.mkDerivation {
  name = "darwin-seed-sigtool";
  allowedReferences = [ ];
  buildCommand = ''
    mkdir -p "$out/bin" check
    cp ${../../sources/tools/sha256.h} sha256.h
    cp ${../../sources/tools/code-directory.h} code-directory.h
    cp ${./ld/macho.h} macho.h
    cp ${./sigtool.c} sigtool.c
    "$CC" sigtool.c -o "$out/bin/sigtool"
    ln -s sigtool "$out/bin/codesign"

    # Re-sign an installed program using the actual Nixpkgs shell API.
    # This signer allocates the signature itself.
    substitute ${signingUtils} utils.sh \
        --replace-fail @sigtool@ "$out" --replace-fail @codesignAllocate@ ""
    source ./utils.sh
    if checkRequiresSignature sigtool.c; then exit 1; fi
    cp "$out/bin/sigtool" check/sigtool
    checkRequiresSignature check/sigtool
    signIfRequired check/sigtool
    check/sigtool --file "$out/bin/sigtool" check-requires-signature
    cp check/sigtool check/sigtool.new
    "$out/bin/codesign" -f -i sigtool -s - check/sigtool.new
    cmp check/sigtool check/sigtool.new
  '';
}
