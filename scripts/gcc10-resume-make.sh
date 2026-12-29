#!/bin/sh
# Resume the same top-level targets as step 55. Keep configure results,
# generated Makefiles and object timestamps intact.
set -eu
ROOT="${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}"
. "$ROOT/scripts/gcc10-env.sh"
gcc10_build_make all-gcc
