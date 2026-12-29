#!/usr/bin/env bash
# Keep one build directory for diagnosing a failed compiler stage.
set -euo pipefail

root=$(cd "$(dirname "$0")/../../.." && pwd)
work=${IMPURE_ROOT:-"$root/work/impure"}
case "$work" in /*) ;; *) work="$PWD/$work" ;; esac
export NIX_BUILD_CORES=${BOOTSTRAP_JOBS:-2}

case "${1:-}" in
    phase44)
        dir="$work/phase44-gcc46-cxx"
        out=${GCC46_CXX_OUT:-"$dir/out"}
        ;;
    phase45)
        dir="$work/phase45-gcc10"
        out=${GCC10_OUT:-"$dir/out"}
        if [ -x "$work/phase44-gcc46-cxx/out/bin/g++" ]; then
            export GCC46_CXX_OUT=${GCC46_CXX_OUT:-"$work/phase44-gcc46-cxx/out"}
        fi
        ;;
    phase46)
        dir="$work/phase46-gcc-latest"
        out=${GCC_LATEST_OUT:-"$dir/out"}
        if [ -x "$work/phase45-gcc10/out/bin/g++" ]; then
            export GCC10_OUT=${GCC10_OUT:-"$work/phase45-gcc10/out"}
        fi
        ;;
    *)
        cat >&2 << 'USAGE'
usage: build-gcc-phase.sh phase44|phase45|phase46
  phase44  GCC 4.6 C++ runtime and drivers
  phase45  GCC 10 built with GCC 4.6
  phase46  latest GCC built with GCC 10

IMPURE_ROOT selects a work directory (default work/impure).
BOOTSTRAP_JOBS sets parallelism (default 2). Set GCC_MODERN_RESUME=1
to reuse a prepared phase45 or phase46 source and build tree.
A local GCC46_CXX_OUT or GCC10_OUT takes precedence over the Nix package.
USAGE
        case "${1:-}" in -h | --help) exit 0 ;; esac
        exit 2
        ;;
esac
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
export out
export REPLAY_MAKE=${BOOTSTRAP_MAKE:-}
mkdir -p "$dir"
"$root/scripts/nix-bootstrap.sh" --impure --file "$root/nix/scripts/impure/gcc-recipe.nix" \
    --argstr phase "$1" --out-link "$dir/recipe"
cd "$dir"
export PATH=/usr/bin:/bin
exec /bin/bash recipe
