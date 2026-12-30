# CMake and config.guess query the running kernel before a full libc is
# available. Build the GNU frontend against a local sys/utsname.h.
{ stage1 }:
let
  seed = import ../stage0 { system = "x86_64-darwin"; };
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-uname";
  version = "5.0";
  src = (import ../archives.nix)."coreutils-5.0.tar.gz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    gzip -dc "$src" | tar xf - "coreutils-$version/src/uname.c" \
        "coreutils-$version/src/*.h" "coreutils-$version/lib"
    cd "coreutils-$version"
    mkdir -p sys "$out/bin"
    cp ${./config.h} config.h
    cp ${./utsname.h} sys/utsname.h
    cp ${./uname.c} darwin.c
    ${seed.tools}/bin/boot-patch -s ${./processor.patch}

    "$CC" -I. -Ilib -DHAVE_CONFIG_H "-DVERSION=\"$version\"" \
        src/uname.c darwin.c \
        lib/{__fpending,closeout,error,exitfail,getopt,getopt1,quotearg,version-etc,xmalloc}.c \
        -o "$out/bin/uname"

    test "$("$out/bin/uname")" = Darwin
    test "$("$out/bin/uname" -m)" = x86_64
    test "$("$out/bin/uname" -p)" = i386
  '';
}
