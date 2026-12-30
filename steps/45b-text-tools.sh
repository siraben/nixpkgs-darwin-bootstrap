#!/bin/sh
# Configure and build scripts use these programs to generate C, headers
# and makefiles. Build them first, without running configure itself.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"
work="$TARGET/work/text-tools"
rm -rf "$work"
mkdir -p "$work/bin"
cd "$work"

unpack() {
    tarball="$ROOT/tarballs/$2.tar.gz"
    boot_verify_tarball "$tarball"
    tar -xzf "$tarball"
    mv "$2" "$1"
}

unpack sed sed-4.0.9
unpack grep grep-2.4
unpack yacc oyacc-6.6
unpack gawk gawk-3.0.4

src="$SOURCES/text-tools"
cp "$src/Makefile" "$src/math.c" .
cp "$src/sed-config.h" sed/config.h
cp "$src/awk-config.h" gawk/config.h
cp sed/lib/regex_.h sed/lib/regex.h
rm gawk/awktab.c

# yacc sets __progname from argv[0]. Its private temporary files stay
# in this build directory. Use the libc's dynamically sized asprintf.
printf '#define HAVE_ASPRINTF 1\n' > yacc/config.h
printf '#define _PATH_TMP "./"\nchar *__progname;\n' > yacc/paths.h

make -r -s -j"${BOOT_GCC46_JOBS:-1}"

# Nixpkgs edits configure in place before running it.
printf 'before\n' > configure
chmod 755 configure
bin/sed -i s/before/after/ configure
test -x configure
test "$(cat configure)" = after

# Check the forms used by Autoconf and the GCC option generators.
joined=$(printf 'a\nb\nc\nd\n' | bin/sed 'N;s/\n/:/')
test "$joined" = "$(printf 'a:b\nc:d\n')"
# Check the two installed matchers themselves, as configure does.
# shellcheck disable=SC2196,SC2197
match=$(printf 'axb\na.b\n' | bin/egrep '^(a|b)' | bin/fgrep -x 'a.b')
test "$match" = 'a.b'
bin/gawk '
  function square(n) { return n * n }
  BEGIN {
    if (square(7) != 49 || sqrt(9) != 3 || system("exit 7") != 7) exit 1
    if (sprintf("%.3g", 999.5) != "1e+03") exit 1
  }'

for tool in sed grep egrep fgrep yacc gawk; do
    install "bin/$tool" "$TARGET/bin/$tool"
done
ln -sf gawk "$TARGET/bin/awk"

# Bash's syntax generator needs getopt, and [[ string =~ pattern ]] needs
# regcomp and regexec. Keep the same objects we just linked into grep.
support="$TARGET/share/grep"
mkdir -p "$support"
cp grep/src/getopt.o grep/src/regex.o grep/src/regex.h "$support/"
