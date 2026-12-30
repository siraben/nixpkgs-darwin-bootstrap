# Only these operations are missing from the earlier Coreutils. Keep
# them off the path that produces the compiler and the first stdenv.
{ stage1 }:
let
  seed = import ../../stage0 { system = "x86_64-darwin"; };
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-coreutils-extra";
  version = "5.0";
  src = (import ../../archives.nix)."coreutils-5.0.tar.gz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    gzip -dc "$src" | tar xf - "coreutils-$version/src" "coreutils-$version/lib"
    cd "coreutils-$version"
    cp ${../../uname/config.h} coreutils.h
    cp ${./config.h} config.h
    cp ${./mktemp.c} mktemp.c
    cp ${./relative.c} relative.c
    for patch in ${../../patches/coreutils-hash-no-float.patch} \
        ${./cp.patch} ${./cut.patch} ${./date.patch} ${./head.patch} \
        ${./paths.patch} ${./stat.patch} ${./tail.patch}; do
        ${seed.tools}/bin/boot-patch -s "$patch"
    done
    source ${./build.sh}
    export PATH="$out/bin:$PATH"

    # The source-date hook uses NUL records, even for filenames with newlines.
    printf 'old\0new\nfile\0' | tail -n1 --zero-terminated | head -c -1 > actual
    printf 'new\nfile' | cmp - actual

    # The strip hook removes the device and inode from each NUL record.
    printf '1-2,lib/a,b\nc\0plain\0' | cut -d, -f2- -z > actual
    printf 'lib/a,b\nc\0plain\0' | cmp - actual

    # Output splitting follows links. The broken-link audit must not.
    mkdir -p prefix/bin prefix/lib
    ln -s ../lib prefix/bin/link
    test "$(readlink -m prefix/bin/link/missing/..)" = "$PWD/prefix/lib"
    test "$(realpath -sm prefix/bin/link/missing)" = "$PWD/prefix/bin/link/missing"
    ln -snrf "$PWD/prefix/lib" prefix/bin/link
    test "$(readlink prefix/bin/link)" = ../lib

    # Directory inputs use GNU cp's fallback when cloning is unavailable.
    mkdir inputs
    printf 'input\n' > inputs/file
    cp -r --preserve=timestamps --reflink=auto -- inputs copy
    cmp inputs/file copy/file

    # patchShebangs restores the timestamp after rewriting the interpreter.
    touch -t 200002291234.56 original
    touch --date "$(stat --printf '%y' original)" rewritten
    stat --printf '%Y' rewritten > actual
    printf %s 951827696 | cmp - actual

    # Perl timestamps config.over from the source epoch, then compares
    # the compiler's preprocessor symbols with its own list.
    test "$(date -d @951827696)" = 'Tue Feb 29 12:34:56 UTC 2000'
    printf 'A\nB\n' > names
    printf 'B\nC\n' | comm -13 names - > actual
    printf 'C\n' | cmp - actual

    test -d "$(mktemp -d)"
    test -f "$(mktemp configure.mtime.reference.XXXXXX)"
  '';
}
