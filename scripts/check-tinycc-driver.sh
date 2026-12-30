#!/bin/sh
# Exercise compilation, linking, header lookup and transitive archive
# selection with the real wrapper. The caller provides an empty directory.
set -eu
cc=$1
run42() {
    status=0
    "$1" || status=$?
    if [ "$status" != 42 ]; then
        echo "$1 returned $status, expected 42" >&2
        exit 1
    fi
}

printf 'int main(void) { return 42; }\n' > hello.c
"$cc" hello.c -o hello
run42 ./hello
if [ "$2" = --smoke ]; then exit 0; fi

ar=$2
fixtures=$3
"$cc" "$fixtures/runtime.c" -o runtime
./runtime --execl
PATH=. ./runtime --execlp
./runtime > runtime.stdout
cmp "$fixtures/runtime.expected" runtime.stdout
printf pending | cmp - on-exit

mkdir -p 'src dir' include ambient
printf '#error read host header\n' > ambient/value.h
printf '#error read host header\n' > ambient/stdio.h
printf '#include <stdio.h>\nint main(void) { return 42; }\n' > include-test.c
CPATH="$PWD/ambient" C_INCLUDE_PATH="$PWD/ambient" "$cc" -c include-test.c -o include-test.o
printf '#define LOCAL 40\n' > 'src dir/local.h'
printf '#include "other.h"\n' > include/value.h
printf '#define OTHER 2\n' > include/other.h
printf '#include "local.h"\n#include "value.h"\nint two(void) { return LOCAL+OTHER; }\n' > 'src dir/two.c'
# The runtime already defines getpid. Pulling the archive's fallback
# into the link would leave an unresolved reference to missing.
printf 'int getpid(void), two(void); int one(void) { return getpid() > 0 ? two() : 1; }\n' > one.c
printf 'int missing(void); int getpid(void) { return missing(); }\n' > unused.c
printf 'int one(void); int main(void) { return one(); }\n' > main.c
"$cc" -o two.o -c -I include -MD -MF two.d -MP -MT two.lo 'src dir/two.c'
grep -q '^two.lo:' two.d
grep -Fxq 'src\ dir/local.h:' two.d
grep -Fxq 'include/other.h:' two.d
"$cc" -c one.c
"$cc" -c unused.c
test ! -e local.h
test ! -e value.h
test ! -e stdio.h
test ! -e .tcc-darwin-header-stamps
"$ar" cr libanswer.a two.o unused.o one.o
export TCC_DARWIN_CACHE_DIR="$PWD/cache"
"$cc" main.c -L . -lanswer -o answer
run42 ./answer
"$cc" main.c libanswer.a -o again
run42 ./again
if "$cc" hello.c -lnot_a_bootstrap_library -o bad 2> missing.log; then
    echo "link with missing library succeeded" >&2
    exit 1
fi
test ! -e bad
echo "tcc-darwin-cc compiled and linked both programs (exit 42)"
