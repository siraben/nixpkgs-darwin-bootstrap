# Use live-bootstrap's first GNU patch until the modern compiler and xz
# are available. The initial patcher suffices to prepare these C sources.
{ stage1 }:
let
  seed = import ../stage0 { system = "x86_64-darwin"; };
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-patch";
  version = "2.5.9";
  src = (import ../archives.nix)."patch-2.5.9.tar.gz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    # Select files only. The archive's directories request setgid bits.
    gzip -dc "$src" | tar xf - "patch-$version/*.[ch]"
    cd "patch-$version"
    chmod u+w patch.c pch.c util.c
    ${seed.tools}/bin/boot-patch -p1 < ${./seed.patch}
    cp ${./seed-config.h} config.h

    mkdir -p "$out/bin"
    "$CC" -I. -DHAVE_CONFIG_H "-DPACKAGE_VERSION=\"$version\"" \
        addext.c argmatch.c backupfile.c basename.c dirname.c error.c \
        getopt.c getopt1.c inp.c maketime.c partime.c patch.c pch.c \
        quote.c quotearg.c quotesys.c util.c version.c xmalloc.c \
        -o "$out/bin/patch"

    printf 'a\n' > patch-smoke-file
    "$out/bin/patch" -p0 < ${./fixtures/default-patch-smoke.diff}
    printf 'b\n' > expected
    cmp expected patch-smoke-file
    "$out/bin/patch" --batch -R -p0 < ${./fixtures/default-patch-smoke.diff}
    printf 'a\n' > expected
    cmp expected patch-smoke-file
  '';
}
