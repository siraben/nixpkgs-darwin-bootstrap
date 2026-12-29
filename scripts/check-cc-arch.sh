#!/bin/sh
# Never let a missing argv[2] select an environment string as the output.
set -eu
cc=$1
m0=${cc%/*}/M0-darwin

# A final token needs no newline. Incomplete macros and strings must
# return status 1 even if EOF arrives partway through a token.
printf 'DEFINE ret C3\nret' > code.M1
"$m0" code.M1 code.hex2
printf 'C3\n' | cmp - code.hex2
for token in 'DEFINE ret' '"unfinished'; do
    printf '%s' "$token" > code.M1
    status=0
    "$m0" code.M1 code.hex2 || status=$?
    test "$status" = 1
done

: > empty.c
"$cc" empty.c program.M1
grep -q '^# Core program$' program.M1
grep -q '^# Program global variables$' program.M1
if "$cc" || "$cc" empty.c || "$cc" missing.c unexpected.M1 || "$cc" empty.c .; then
    echo "cc_arch accepted bad arguments or a failed open" >&2
    exit 1
fi
test ! -e unexpected.M1

# The token reader must stop at end of input inside a comment.
printf '/*' > unfinished.c
"$cc" unfinished.c comment.M1
cmp program.M1 comment.M1
