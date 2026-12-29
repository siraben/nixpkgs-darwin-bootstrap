#!/bin/sh
# Bootstrap the Intel Darwin compiler from the 4 KiB seed.
# Read steps/manifest for the build order shared with Nix.
set -eu
unset CDPATH
# GCC sorts its option names before merging adjacent duplicates.
# Locale-dependent sorting can separate two copies of the same name.
export PATH=/usr/bin:/bin LC_ALL=C LANG=C
ROOT=$(cd "$(dirname "$0")" && pwd)
SEED=$ROOT/seed
SOURCES=$ROOT/sources
STEPS=$ROOT/steps
TARGET=${TARGET:-$ROOT/target}
case "$TARGET" in /*) ;; *) TARGET=$PWD/$TARGET ;; esac
export ROOT SEED SOURCES STEPS TARGET

fail() {
    echo "$*" >&2
    exit 2
}

# The signer is built in step 14d. The seed always keeps its original bytes.
export BOOT_SIGN_EXECUTABLES="${BOOT_SIGN_EXECUTABLES:-1}"
BOOT_METRICS=${BOOT_METRICS:-1}
BOOT_TIMINGS_FILE=${BOOT_TIMINGS_FILE:-}
case "$BOOT_SIGN_EXECUTABLES" in
    0 | 1) ;;
    *) fail "BOOT_SIGN_EXECUTABLES must be 0 or 1" ;;
esac
case "$BOOT_METRICS" in
    0 | 1) ;;
    *) fail "BOOT_METRICS must be 0 or 1" ;;
esac

# The stages run in order. Only independent compilations within a stage
# share this worker budget. MesCC caps it at four to bound memory use.
jobs=${BOOT_JOBS:-2}
export BOOT_MESCC_JOBS="${BOOT_MESCC_JOBS:-$jobs}"
export BOOT_GCC46_JOBS="${BOOT_GCC46_JOBS:-$jobs}"
export BOOT_GCC10_JOBS="${BOOT_GCC10_JOBS:-$jobs}"
for n in "$jobs" "$BOOT_MESCC_JOBS" "$BOOT_GCC46_JOBS" "$BOOT_GCC10_JOBS"; do
    case "$n" in
        0* | *[!0-9]*) fail "expected a positive worker count, got $n" ;;
    esac
done

# Resolve both prefixes before resetting any previous build. A stop
# prefix selects the first match at or after the requested start.
first=
last=
while read -r name _; do
    case "$name" in '' | '#'*) continue ;; esac
    if [ -z "$first" ]; then
        case "$name" in "${BOOT_START_FROM:-}"*) first=$name ;; *) continue ;; esac
    fi
    test -f "$STEPS/$name.sh" || fail "missing step $name"
    last=$name
    if [ -n "${BOOT_STOP_AFTER:-}" ]; then
        case "$name" in "$BOOT_STOP_AFTER"*) break ;; esac
    fi
done < "$STEPS/manifest"
test -n "$first" || fail "no step starts with ${BOOT_START_FROM:-}"
case "$last" in
    "${BOOT_STOP_AFTER:-}"*) ;;
    *) fail "no step starts with $BOOT_STOP_AFTER at or after $first" ;;
esac

mode=reset
if [ -n "${BOOT_START_FROM:-}" ]; then mode=resume; fi
/bin/sh "$ROOT/scripts/prepare-target.sh" "$mode" "$TARGET"
mkdir -p "$TARGET/bin" "$TARGET/share"
export PATH="$TARGET/bin:/usr/bin:/bin"

measure=no
if [ "$BOOT_METRICS" = 1 ] || [ -n "$BOOT_TIMINGS_FILE" ]; then
    # shellcheck source=scripts/boot-metrics.sh
    . "$ROOT/scripts/boot-metrics.sh"
    start_metrics
    measure=yes
fi

printf 'Building %s through %s in %s\n' "$first" "$last" "$TARGET"
count=0
while read -r name _ outputs; do
    case "$name" in '' | '#'*) continue ;; esac
    if [ "$count" = 0 ] && [ "$name" != "$first" ]; then continue; fi
    count=$((count + 1))
    printf '\n== %s ==\n' "$name"
    # A configure probe must never read the next row of the manifest.
    set -- /bin/sh "$ROOT/scripts/run-bootstrap-step.sh" "$STEPS/$name.sh" "$outputs"
    if [ "$measure" = yes ]; then
        measure_step "$count" "$name" "$@" < /dev/null
    else
        (cd "$ROOT" && "$@" < /dev/null)
    fi
    if [ "$name" = "$last" ]; then break; fi
done < "$STEPS/manifest"
printf '\nCompleted %d steps. Tools are in %s/bin\n' "$count" "$TARGET"
