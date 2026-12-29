#!/bin/sh
# Both the Mes and SysV runtimes must take TinyCC's error recovery path.
# Use the same translation units for the first and self-built compilers.
set -eu
cc=$1

cp "$SOURCES/tinycc-fixtures/hello.c" .
"$cc" -E hello.c > hello.i
grep -q 'return 42' hello.i
"$cc" -c hello.c -o hello.o
test "$(od -An -tx1 -N4 hello.o | tr -d ' \n')" = 7f454c46

# A crash also returns a nonzero status. Require an ordinary diagnostic.
printf '#error bootstrap-diagnostic\n' > reject.c
status=0
"$cc" -c reject.c -o reject.o 2> reject.log || status=$?
test "$status" = 1
grep -q bootstrap-diagnostic reject.log
test ! -e reject.o
