#!/usr/bin/env bash
# Replay the strict Hello recipe. Keep each run so a failed configure or
# build can be compared with a previous one in the same directory.
set -euo pipefail

root=$(cd "$(dirname "$0")/../../.." && pwd)
work=${IMPURE_ROOT:-"$root/work/impure"}
base=${HELLO_BUILD_DIR:-"$work/hello"}
mkdir -p "$base"
dir=$(mktemp -d "$(cd "$base" && pwd)/run.XXXXXXXX")
echo "GNU Hello build directory $dir"

# Prefer an explicit compiler, then a local phase46, then the strict
# compiler in Nix. MAKE_OUT and AR_OUT can also select local inputs.
if [ -z "${GCC_PREFIX:-}" ] && [ -x "$work/phase46-gcc-latest/out/bin/gcc" ]; then
    export GCC_PREFIX="$work/phase46-gcc-latest/out"
fi
for name in GCC_PREFIX MAKE_OUT AR_OUT HELLO_SRC; do
    if [ -n "${!name:-}" ]; then
        value=$(cd "${!name}" && pwd)
        export "$name=$value"
    fi
done
export out="$dir/out" NIX_BUILD_CORES=${BOOTSTRAP_JOBS:-2}
"$root/scripts/nix-bootstrap.sh" --impure --file "$root/nix/scripts/impure/gcc-recipe.nix" \
    --argstr phase hello --out-link "$dir/recipe"
cd "$dir"
export PATH=/usr/bin:/bin
exec /bin/bash recipe
