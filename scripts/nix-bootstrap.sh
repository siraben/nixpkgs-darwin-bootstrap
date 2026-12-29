#!/bin/sh
# Build the Nixpkgs-backed Intel chain locally, including under Rosetta.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/scripts/nix-bootstrap-env.sh"
cd "$ROOT"
if [ "$#" -eq 0 ]; then set -- .#gnu-hello-hash-comparison; fi
exec nix build --option sandbox true --print-out-paths \
    --max-jobs "${NIX_MAX_JOBS:-2}" --cores "${NIX_CORES:-4}" "$@"
