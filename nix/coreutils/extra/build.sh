# shellcheck shell=bash
set -eu -o pipefail
: "${CC:?}" "${out:?}" "${version:?}"
mkdir -p "$out/bin"
common=(lib/{__fpending,closeout,error,exitfail,getopt,getopt1,quotearg,version-etc,xmalloc}.c)
count=(lib/{posixver,safe-read,strtoumax,xstrtoumax}.c)
build_coreutil() {
    local program="$1"
    shift
    "$CC" -I. -Ilib -DHAVE_CONFIG_H "-DVERSION=\"$version\"" \
        -include config.h "src/$program.c" "${common[@]}" "$@" -o "$out/bin/$program"
}
build_coreutil head "${count[@]}"
build_coreutil tail "${count[@]}" \
    lib/{argmatch,memrchr,offtostr,quote,xnanosleep,xstrtod,xstrtoul}.c
build_coreutil cp src/{copy,cp-hash}.c \
    lib/{acl,addext,argmatch,backupfile,basename,dirname,euidaccess,full-write,hash,hash-pjw}.c \
    lib/{makepath,path-concat,quote,safe-read,safe-write,same,savedir,stpcpy,stripslash}.c \
    lib/{xreadlink,xstrdup,rpmatch,yesno,save-cwd,xgetcwd}.c

"$CC" mktemp.c -o "$out/bin/mktemp"
