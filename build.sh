#!/bin/sh
# Replay the x86_64 Darwin bootstrap in step order. Nix is optional.
# The shell path uses the 4 KiB seed, checked-in sources and pinned
# archives. Darwin provides the runtime, shell utilities
# and the Mach-O tools for the GCC 10 target runtime.
# See README.md for the build boundary and the separate goal test.
set -eu

export PATH=/usr/bin:/bin LC_ALL=C LANG=C
unset CDPATH
ROOT="$(cd -- "$(dirname -- "$0")" && pwd)"
SEED="$ROOT/seed"
SOURCES="$ROOT/sources"
STEPS="$ROOT/steps"
## TARGET defaults to $ROOT/target but may be overridden, so a reproducibility
## verification run can build into a scratch dir without destroying an existing
## target tree:  TARGET=/path/to/scratch sh build.sh
TARGET="${TARGET:-$ROOT/target}"
case "$TARGET" in /*) ;; *) TARGET=$PWD/$TARGET ;; esac

## Contract with steps/*.sh: every step locates its inputs and outputs
## through these five exported variables plus PATH; steps take no
## positional arguments.
export ROOT SEED SOURCES STEPS TARGET

# Step 14d builds the signer from source. Keep the seed byte-identical.
BOOT_SIGN_EXECUTABLES="${BOOT_SIGN_EXECUTABLES:-1}"
case "$BOOT_SIGN_EXECUTABLES" in
  0 | 1) ;;
  *)
    echo "BOOT_SIGN_EXECUTABLES must be 0 or 1" >&2; exit 1
    ;;
esac
export BOOT_SIGN_EXECUTABLES

# Resolve the selected range before touching any previous build. Prefixes
# select the first matching step, so "14" stops at kaem and "14b" at boot-patch.
BOOT_METRICS="${BOOT_METRICS:-1}"
case "$BOOT_METRICS" in 0 | 1) ;; *)
  echo "BOOT_METRICS must be 0 or 1" >&2; exit 2
  ;;
esac
first=
last=
while read -r name _; do
  case "$name" in '' | '#'*) continue ;; esac
  step="$STEPS/$name.sh"
  [ -f "$step" ] || {
    echo "missing step $step" >&2; exit 1
  }
  if [ -z "$first" ]; then
    case "$name" in "${BOOT_START_FROM:-}"*) first=$step ;; *) continue ;; esac
  fi
  case "$name" in "${BOOT_STOP_AFTER:-}"*) last=$step ;; esac
  if [ -n "${BOOT_STOP_AFTER:-}" ] && [ -n "$last" ]; then break; fi
done <"$STEPS/manifest"
if [ -z "$first" ]; then
  echo "BOOT_START_FROM did not match any step prefix: ${BOOT_START_FROM:-}" >&2
  exit 1
fi
if [ -z "$last" ]; then
  echo "BOOT_STOP_AFTER did not match any selected step prefix: $BOOT_STOP_AFTER" >&2
  exit 1
fi

mode=reset
[ -z "${BOOT_START_FROM:-}" ] || mode=resume
/bin/sh "$ROOT/scripts/prepare-target.sh" "$mode" "$TARGET"
mkdir -p "$TARGET/bin" "$TARGET/share"
export PATH="$TARGET/bin:/usr/bin:/bin"

## Byte (C) collation for the whole chain.  gcc-4.6's option machinery
## sorts its .opt records with awk and dedups adjacent identical option
## names; under a UTF-8 locale the attribute strings collate apart, so
## e.g. the two '-C' records are separated by '-CC'/'-c' and dedup fails,
## yielding "redefinition of enumerator 'OPT_C'" in the generated
## options.h.  C collation keeps identical names adjacent.
## Metrics (measurement only; BOOT_METRICS=0 disables).  Per step, the
## step's wall/user/sys time and the largest single-process max RSS come from
## /usr/bin/time -l; a background sampler (scripts/boot-rss-sampler.sh)
## records the summed RSS of the whole build process tree.  Results land in
## $BOOT_METRICS_DIR (default $TARGET/metrics): steps.tsv, rss-samples.tsv,
## and a summary via scripts/boot-metrics-report.sh.
METRICS="${BOOT_METRICS_DIR:-$TARGET/metrics}"
if [ "$BOOT_METRICS" = 1 ]; then
  mkdir -p "$METRICS"
  [ -f "$METRICS/steps.tsv" ] ||
    printf 'step\twall_s\tuser_s\tsys_s\tmax_rss_kib\tpeak_footprint_kib\n' >"$METRICS/steps.tsv"
  echo init >"$METRICS/current"
  /bin/sh "$ROOT/scripts/boot-rss-sampler.sh" $$ "$METRICS" 1 </dev/null >/dev/null 2>&1 &
  sampler_pid=$!
  trap 'kill "$sampler_pid" 2>/dev/null || true' EXIT
fi

## Review-suite timing is optional and coexists with the original RSS metrics.
## Measure the signing wrapper once, not the bare step, so signing failures and
## overhead stay inside the same correctness and timing boundary.
BOOT_TIMINGS_FILE="${BOOT_TIMINGS_FILE:-}"
BOOT_TIMING_DIR="${BOOT_TIMING_DIR:-${BOOT_TIMINGS_FILE}.d}"
if [ -n "$BOOT_TIMINGS_FILE" ]; then
  mkdir -p "$(dirname -- "$BOOT_TIMINGS_FILE")" "$BOOT_TIMING_DIR"
  printf 'index\tstage\tstarted\tended\telapsed_seconds\texit_code\treal_seconds\tuser_seconds\tsys_seconds\tmax_rss_bytes\tmajor_faults\tminor_faults\tfs_inputs\tfs_outputs\ttime_log\n' >"$BOOT_TIMINGS_FILE"
fi

printf '== bootstrap driver ==\n'
printf '   seed: %s\n' "$SEED"
printf '   target: %s\n' "$TARGET"
printf '   PATH: %s\n' "$PATH"
printf '\n'

step_count=0
while read -r step_name _ outputs; do
  case "$step_name" in '' | '#'*) continue ;; esac
  step="$STEPS/$step_name.sh"
  if [ -n "$first" ]; then
    [ "$step" = "$first" ] || continue
    first=
  fi
  printf '== %s ==\n' "$step_name"
  # Configure probes can read makefiles from stdin. Give them EOF so
  # they cannot consume the manifest or block waiting for a terminal.
  if [ "$BOOT_METRICS" = 1 ] || [ -n "$BOOT_TIMINGS_FILE" ]; then
    if [ "$BOOT_METRICS" = 1 ]; then
      echo "$step_name" >"$METRICS/current"
      t="$METRICS/$step_name.time"
    else
      t="$BOOT_TIMING_DIR/$step_name.time"
    fi
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
      timing_started=$(date -Iseconds)
      timing_start_ns=$(date +%s%N)
    fi
    if (cd "$ROOT" && /usr/bin/time -l -o "$t" /bin/sh "$ROOT/scripts/run-bootstrap-step.sh" "$step" "$outputs" </dev/null); then
      timing_rc=0
    else
      timing_rc=$?
    fi
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
      timing_end_ns=$(date +%s%N)
      timing_ended=$(date -Iseconds)
      timing_elapsed=$(awk -v start="$timing_start_ns" -v end="$timing_end_ns" 'BEGIN { printf "%.9f", (end - start) / 1000000000 }')
      timing_log="$BOOT_TIMING_DIR/$step_name.time"
      [ "$t" = "$timing_log" ] || cp "$t" "$timing_log"
      timing_major=$(awk '/page faults/ && !/reclaims/ { print $1; exit }' "$t")
      timing_minor=$(awk '/page reclaims/ { print $1; exit }' "$t")
      timing_inputs=$(awk '/block input operations/ { print $1; exit }' "$t")
      timing_outputs=$(awk '/block output operations/ { print $1; exit }' "$t")
    fi
    ## time -l reports maximum resident set size in bytes on macOS.
    read -r wall user kernel <<EOF
$(sed -n 's/^ *\([0-9.]*\) real *\([0-9.]*\) user *\([0-9.]*\) sys.*/\1 \2 \3/p' "$t")
EOF
    rss=$(sed -n 's/^ *\([0-9]*\)  *maximum resident set size.*/\1/p' "$t")
    fp=$(sed -n 's/^ *\([0-9]*\)  *peak memory footprint.*/\1/p' "$t")
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$((step_count + 1))" "$step_name" "$timing_started" "$timing_ended" \
        "$timing_elapsed" "$timing_rc" "$wall" "$user" "$kernel" "${rss:-}" \
        "$timing_major" "$timing_minor" "$timing_inputs" "$timing_outputs" \
        "$timing_log" >>"$BOOT_TIMINGS_FILE"
    fi
    [ "$timing_rc" -eq 0 ] || exit "$timing_rc"
    if [ "$BOOT_METRICS" = 1 ]; then
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$step_name" "$wall" "$user" "$kernel" \
        "$((${rss:-0} / 1024))" "$((${fp:-0} / 1024))" >>"$METRICS/steps.tsv"
      printf '   %ss wall, max rss %s MiB\n' "${wall:-?}" "$((${rss:-0} / 1048576))"
    fi
  else
    (cd "$ROOT" && /bin/sh "$ROOT/scripts/run-bootstrap-step.sh" "$step" "$outputs" </dev/null)
  fi
  step_count=$((step_count + 1))
  printf '   ok\n\n'
  if [ "$step" = "$last" ]; then
    if [ -n "${BOOT_STOP_AFTER:-}" ]; then
      printf '== stopping after %s (BOOT_STOP_AFTER) ==\n' "$step_name"
    fi
    break
  fi
done <"$STEPS/manifest"

printf '== done; %d steps ==\n' "$step_count"
printf 'built binaries:\n'
ls -la "$TARGET/bin/"
