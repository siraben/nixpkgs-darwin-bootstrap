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
# Match XNU's sys/param.h limit on nested symlink resolution.
paths=(-DMAXSYMLINKS=32 lib/{basename,canonicalize,xreadlink,xgetcwd}.c)
build_coreutil readlink "${paths[@]}"
ln -s readlink "$out/bin/realpath"
build_coreutil ln "${paths[@]}" relative.c \
    lib/{addext,argmatch,backupfile,dirname,isdir,quote,rpmatch,same,stpcpy,stripslash,yesno,xstrdup}.c

# Only the C locale is available. Its collation order is bytewise.
build_coreutil comm -Dstrcoll=strcmp lib/{hard-locale,linebuffer,memcoll,xmemcoll}.c
build_coreutil cut lib/{getstr,quote,xstrdup}.c
build_coreutil head "${count[@]}"
build_coreutil tail "${count[@]}" \
    lib/{argmatch,memrchr,offtostr,quote,xnanosleep,xstrtod,xstrtoul}.c
# Coreutils 5.0 includes both the generated date parser and nstrftime.
# The earlier touch omits the parser to keep the compiler path small.
dates=(lib/{argmatch,getdate,posixtm,posixver,quote}.c)
build_coreutil touch "${dates[@]}"
build_coreutil date "${dates[@]}" -Dmy_strftime=nstrftime -DHAVE_TZNAME=1 \
    lib/{getline,getstr,gettime,strftime}.c
build_coreutil stat -Dmy_strftime=nstrftime lib/{file-type,filemode,quote,strftime,xreadlink,xstrdup}.c
build_coreutil cp src/{copy,cp-hash}.c \
    lib/{acl,addext,argmatch,backupfile,basename,dirname,euidaccess,full-write,hash,hash-pjw}.c \
    lib/{makepath,path-concat,quote,safe-read,safe-write,same,savedir,stpcpy,stripslash}.c \
    lib/{xreadlink,xstrdup,rpmatch,yesno,save-cwd,xgetcwd}.c

"$CC" mktemp.c -o "$out/bin/mktemp"
