# The early linker needs only TinyCC and the bootstrap headers. Keep the
# load-command definitions here small enough to inspect without an SDK.
{ stage1 }:
stage1.stdenv.mkDerivation {
  name = "darwin-seed-ld";
  allowedReferences = [ ];
  buildCommand = ''
    mkdir -p "$out/bin"
    cp ${../../sources/tools/sha256.h} sha256.h
    cp ${../../sources/tools/code-directory.h} code-directory.h
    cp ${./ld/macho.h} macho.h
    cp ${./ld/ld.h} ld.h
    "$CC" -I. ${./ld/main.c} ${./ld/response.c} ${./ld/input.c} ${./ld/resolve.c} ${./ld/tbd.c} \
        ${./ld/layout.c} ${./ld/relocate.c} ${./ld/exports.c} ${./ld/output.c} -o "$out/bin/ld"
  '';
}
