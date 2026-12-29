#!/bin/sh
# Never let a missing argv[2] select an environment string as the output.
set -eu
cc=$1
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
