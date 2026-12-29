#!/bin/sh
# Extend step 25 with the functions TinyCC needs, including fprintf and setjmp.
set -eu
exec /bin/sh "$ROOT/scripts/mescc-libc-step.sh" libc-tcc
