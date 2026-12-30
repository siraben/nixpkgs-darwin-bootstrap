# The first tar can unpack sources piped through gzip. Once bzip2 and
# XZ Utils exist, teach the same release Nixpkgs' ordinary unpack hook.
{
  stage1,
  bzip2,
  xz,
}:
let
  seed = import ../stage0 { system = "x86_64-darwin"; };
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-tar";
  version = "1.12";
  src = (import ../archives.nix)."tar-1.12.tar.gz";
  allowedReferences = [
    seed.file-tools
    bzip2
  ];
  buildCommand = ''
    set -o pipefail
    gzip -dc "$src" | tar xf -
    cd "tar-$version"
    for patch in ${../file-tools/ustar.patch} ${../file-tools/pax.patch} ${./archive.patch}; do
        ${seed.tools}/bin/boot-patch -s "$patch"
    done
    cp ${./config.h} config.h
    rm lib/getdate.c
    ${seed.byacc}/bin/byacc -o lib/getdate.c lib/getdate.y
    sed -i '/setgrent ();/d' src/names.c
    mkdir -p "$out/bin"
    "$CC" -I. -Ilib -DHAVE_CONFIG_H -include stdlib.h \
        -include string.h -include unistd.h -include utime.h \
        lib/{argmatch,backupfile,error,fnmatch,getdate,getopt,getopt1,getversion}.c \
        lib/{modechange,msleep,xgetcwd,xmalloc,xstrdup}.c \
        src/{arith,buffer,compare,create,delete,extract,incremen,list,mangle}.c \
        src/{misc,names,open3,rtapelib,tar,update}.c -o "$out/bin/tar"

    for name in gunzip uncompress zcat; do
        ln -s ${seed.file-tools}/bin/gzip "$out/bin/$name"
    done
    for name in bunzip2 bzcat; do
        ln -s ${bzip2}/bin/bzip2 "$out/bin/$name"
    done

    # Exercise the pinned setup hook. A read-only archive member must
    # become writable before the next phase can patch it.
    export PATH="$out/bin:${bzip2}/bin:${xz}/bin:$PATH"
    printf 'Darwin\n' > input
    chmod 444 input
    tar cf input.tar input
    gzip -nc input.tar > input.tar.gz
    bzip2 -c input.tar > input.tar.bz2
    xz -c input.tar > input.tar.xz
    for archive in input.tar input.tar.*; do
        mkdir "$archive.dir"
        (cd "$archive.dir" && unpackFile "../$archive" && test -w input && cmp input ../input)
    done
  '';
}
