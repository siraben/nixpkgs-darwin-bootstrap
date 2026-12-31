#!/bin/sh
# Build a noninteractive shell for the first Nixpkgs setup script.
set -eu
: "${src:?}" "${tools:?}" "${byacc:?}" "${coreutils:?}" "${releases:?}" "${out:?}"
: "${ranlib:?}" "${converter:?}" "${compat:?}" "${grammar:?}" "${jobControl:?}"
: "${files:?}" "${pipeSize:?}"
export PATH="$byacc/bin:$tools/bin:$coreutils/bin:$files/bin:/usr/bin:/bin" LC_ALL=C
mkdir -p build "$out/bin"
gzip -dc "$src" > bash.tar
tar xf bash.tar
mv bash-5.3 source
cd source

# Apply the numbered releases in order. The first patcher can check all
# the context once Gawk has translated the headers and change markers.
# shellcheck disable=SC2086 # Nix store paths, one per patch.
gawk -f "$converter" $releases > ../upstream.patch
boot-patch -s ../upstream.patch
boot-patch -s "$pipeSize"
boot-patch -s "$compat"
boot-patch -s "$grammar"
rm y.tab.c y.tab.h
cd ../build

# Bash parses a command substitution while reading its enclosing command.
# Each invocation needs its own lookahead token and parser stack.
export YACC="byacc -P"
byacc -P -d ../source/parse.y

export CC="$tools/bin/tcc-darwin-cc" AR="$tools/bin/boot-ar" RANLIB="$ranlib"
# The compiler driver links through hex2. Keep configure from looking
# for a host assembler, linker or strip program.
export LD=false AS=false NM=false STRIP=false
export CC_FOR_BUILD="$CC" CPP="$CC -E" BOOT_AR="$AR" CFLAGS=-O0 CFLAGS_FOR_BUILD=-O0
export CONFIG_SHELL=/bin/sh SHELL=/bin/sh INSTALL="$coreutils/bin/install" INTLBISON=:
export TCC_DARWIN_CACHE_DIR="$PWD/cache"
export bash_cv_dev_fd=absent bash_cv_dev_stdin=absent

# Reuse grep's matcher for [[ =~ ]] and its option parser for mksyntax.
support="$tools/share/grep"
export ac_cv_func_regcomp=yes ac_cv_func_regexec=yes

# Select Bash's integer wait status interface. The alternative requires
# the pre-POSIX union wait, which Darwin no longer uses.
export CPPFLAGS="-I$support -include sys/types.h -include errno.h -include limits.h -D_POSIX_VERSION=198808L"

# Only jobs.c tracks every member of a pipeline for PIPESTATUS and
# pipefail, even in noninteractive shells. Let configure link its
# tcgetpgrp probe and see XNU's WUNTRACED waitpid option.
"$CC" -c "$jobControl" -o job-control.o
export LIBS="$PWD/job-control.o" CPPFLAGS="$CPPFLAGS -DWUNTRACED=2"
../source/configure --prefix="$out" \
    --build=x86_64-apple-darwin --host=x86_64-apple-darwin \
    --without-bash-malloc --disable-command-timing --disable-multibyte \
    --disable-nls --disable-readline --disable-history --enable-job-control \
    --disable-progcomp --disable-bang-history --disable-restricted \
    --disable-net-redirections --disable-rpath --disable-threads \
    --disable-debugger --disable-help-builtin --disable-coprocesses \
    --disable-function-import

grep -q '^#define JOB_CONTROL 1$' config.h
# With NLS disabled bindtextdomain expands to its directory argument.
# TinyCC retains that literal. Keep the output path out of the signed
# image so Nix can compare a rebuild without rewriting its signature.
make -j"${NIX_BUILD_CORES:-1}" localedir= CPPFLAGS_FOR_BUILD="$CPPFLAGS -include getopt.h" \
    LIBS_FOR_BUILD="$support/getopt.o" LOCAL_LIBS="$support/regex.o" bash

./bash --noprofile --norc -ec '
    set -o pipefail
    if (exit 3) | (exit 7) | true; then
        exit 1
    else
        [[ "$? ${PIPESTATUS[*]}" == "7 3 7 0" ]]
    fi
    words=("a b" "$(printf "%s\n" foo42 | grep 42)")
    [[ ${words[0]} == "a b" && ${words[1]} =~ ^foo([0-9]+)$ ]]
    [[ ${BASH_REMATCH[1]} == 42 ]]
    printf -v letter "%b" "\\x41"
    [[ $letter == A ]]
    read -r line <<EOF
hello $letter
EOF
    [[ $line == "hello A" ]]
'
install bash "$out/bin/bash"
ln -s bash "$out/bin/sh"
