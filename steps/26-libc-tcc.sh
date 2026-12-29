#!/bin/sh
# Build the extended libc (including fprintf and setjmp) used by step 27.
set -eu
exec /bin/sh "$ROOT/scripts/mescc-libc-step.sh" libc-tcc
