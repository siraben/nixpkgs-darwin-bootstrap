# shellcheck shell=bash
# shellcheck disable=SC2154 # Nix exports out and version.
# Derive gnulib's missing file-type predicates from its header template.
sed -e 's|^#@INCLUDE_NEXT@ @NEXT_SYS_STAT_H@|#include <sys/stat.h>|' \
    -e 's/@HAVE_LSTAT@/1/g' -e 's/@HAVE_DECL_MKDIR@/1/g' \
    -e 's/@HAVE_IO_H@/0/g' gnulib/lib/sys_stat.in.h > stat-macros.h

mkdir -p "$out/bin"
flags=(-I. -Ilib -Ignulib/lib -DHAVE_CONFIG_H "-DVERSION=\"$version\"" -include stat-macros.h)
common=(
    find/version.c lib/{buildcmd,gnulib-version}.c
    gnulib/lib/{close-stream,closein,closeout,error,exitfail,fpending,quotearg,xalloc-die,xmalloc}.c
)
"$CC" "${flags[@]}" "${common[@]}" \
    xargs/xargs.c gnulib/lib/{getopt,getopt1}.c -o "$out/bin/xargs"
"$CC" "${flags[@]}" "${common[@]}" seed.c \
    find/{find,fstype,parser,pred,tree,util}.c \
    lib/{extendbuf,listfile,nextelem,printquoted,qmark,regextype,savedirinfo}.c \
    gnulib/lib/{areadlink-with-size,argmatch,basename,canonicalize,dirname,dup-safer}.c \
    gnulib/lib/{file-set,filemode,fnmatch,fopen-safer,hash,hash-pjw,hash-triple,human}.c \
    gnulib/lib/{idcache,modechange,mountlist,progname,quote,regex,same,stripslash}.c \
    gnulib/lib/{strndup,strnlen,strtoumax,xgetcwd,xstrndup,xstrtoumax,yesno}.c \
    -o "$out/bin/find"

# Make sure xargs receives a single path even when it contains a space.
mkdir -p test/sub
touch 'test/sub/a b.C'
"$out/bin/find" test -type f -iname '*.c' -print0 |
    "$out/bin/xargs" -0 -r printf '<%s>\n' > actual
printf '<test/sub/a b.C>\n' > expected
cmp expected actual
touch test/sub/configure test/configure
chmod +x test/sub/configure
"$out/bin/find" test -executable -type f -name configure -exec echo {} + > actual
printf 'test/sub/configure\n' > expected
cmp expected actual
