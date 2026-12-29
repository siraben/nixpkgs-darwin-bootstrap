#!/usr/bin/env bash
# Maintainer checks only. None of these tools enters a bootstrap build.
set -euo pipefail
cd "$(dirname "$0")/.."

# Check each tracked source once. Ports that follow the upstream runtime
# or SDK layout keep their original formatting.
shell=()
nix=()
python=()
c=()
while IFS= read -r -d '' path; do
    if [ -L "$path" ]; then continue; fi
    case "$path" in
        nix/vendor/* | sources/stage0-posix/*) continue ;;
        *.sh | scripts/boot-ranlib | scripts/gxx-cpp | scripts/tcc-cpp) shell+=("$path") ;;
        *.nix) nix+=("$path") ;;
        *.py) python+=("$path") ;;
        nix/bootstrap/headers/* | nix/mes-darwin/* | nix/M2libc/*) continue ;;
        *.c | *.h) c+=("$path") ;;
    esac
done < <(git ls-files -z)

shellcheck -x -P . "${shell[@]}"
shfmt -i 4 -ci -sr -d "${shell[@]}"
nixfmt --check "${nix[@]}"
clang-format --dry-run --Werror "${c[@]}"
ruff check "${python[@]}"
ruff format --check "${python[@]}"

# Set TARGET to a completed shell build to include executable checks.
python3 -m unittest discover -s tests
for test in scripts/test-*.py; do
    python3 "$test"
done
