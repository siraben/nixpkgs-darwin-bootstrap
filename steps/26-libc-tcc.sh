#!/bin/sh
# Extend step 25 with the functions TinyCC needs, including fprintf and setjmp.
set -eu
exec /bin/sh "$ROOT/scripts/build-mescc-libc.sh" libc-tcc
