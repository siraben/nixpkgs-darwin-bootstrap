#!/bin/sh
# Time one list of bootstrap stages and record the hash of each output.

set -eu

ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
. "$ROOT/scripts/benchmark-lib.sh"
benchmark_lock_power_mode
SYSTEM="${SYSTEM:-$(nix eval --impure --raw --expr builtins.currentSystem)}"
FLAKE_REF="${FLAKE_REF:-.}"
MODE="${MODE:-rebuild}"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOGDIR="${LOGDIR:-/private/tmp/nixpkgs-darwin-bootstrap-e2e-${SYSTEM}-${STAMP}}"
CHECK_INTERVAL_SECONDS="${CHECK_INTERVAL_SECONDS:-1200}"
NIX_SANDBOX="${NIX_SANDBOX:-true}"
NIX_SUBSTITUTE="${NIX_SUBSTITUTE:-false}"
NIX_MAX_JOBS="${NIX_MAX_JOBS:-1}"
NIX_CORES="${NIX_CORES:-4}"
NIX_PRINT_BUILD_LOGS="${NIX_PRINT_BUILD_LOGS:-0}"
NIX_BUILD_TIMINGS="${NIX_BUILD_TIMINGS:-0}"
NIX_KEEP_INPUTS="${NIX_KEEP_INPUTS:-0}"

case "$MODE" in
    build | fresh | rebuild) ;;
    *)
        echo "MODE must be 'build', 'fresh', or 'rebuild' (got '$MODE')" >&2
        exit 2
        ;;
esac

case "$NIX_PRINT_BUILD_LOGS:$NIX_BUILD_TIMINGS:$NIX_KEEP_INPUTS" in
    [01]:[01]:[01]) ;;
    *)
        echo "NIX_PRINT_BUILD_LOGS, NIX_BUILD_TIMINGS and NIX_KEEP_INPUTS must be 0 or 1" >&2
        exit 2
        ;;
esac

case "$CHECK_INTERVAL_SECONDS" in
    '' | *[!0-9]*)
        echo "CHECK_INTERVAL_SECONDS must be a positive integer (got '$CHECK_INTERVAL_SECONDS')" >&2
        exit 2
        ;;
    0)
        echo "CHECK_INTERVAL_SECONDS must be greater than zero" >&2
        exit 2
        ;;
esac

for boolean_setting in "$NIX_SANDBOX" "$NIX_SUBSTITUTE"; do
    case "$boolean_setting" in
        true | false) ;;
        *)
            echo "NIX_SANDBOX and NIX_SUBSTITUTE must be true or false" >&2; exit 2
            ;;
    esac
done
for numeric_setting in "$NIX_MAX_JOBS" "$NIX_CORES"; do
    case "$numeric_setting" in
        '' | *[!0-9]* | 0)
            echo "NIX_MAX_JOBS and NIX_CORES must be positive integers" >&2; exit 2
            ;;
    esac
done

mkdir -p "$LOGDIR/stages"
benchmark_guard /bin/sh
. "$ROOT/scripts/nix-bootstrap-env.sh"

{
    echo "started=$(date -Iseconds)"
    echo "system=$SYSTEM"
    echo "mode=$MODE"
    echo "root=$ROOT"
    echo "flake_ref=$FLAKE_REF"
    echo "uname=$(uname -a)"
    echo "macos=$(sw_vers -productVersion) build=$(sw_vers -buildVersion)"
    echo "cpu=$(sysctl -n machdep.cpu.brand_string)"
    echo "model=$(sysctl -n hw.model)"
    echo "mem_bytes=$(sysctl -n hw.memsize)"
    echo "ncpu=$(sysctl -n hw.ncpu) physical=$(sysctl -n hw.physicalcpu) logical=$(sysctl -n hw.logicalcpu)"
    echo "check_interval_seconds=$CHECK_INTERVAL_SECONDS"
    echo "nix_sandbox=$NIX_SANDBOX"
    echo "nix_substitute=$NIX_SUBSTITUTE"
    echo "nix_max_jobs=$NIX_MAX_JOBS"
    echo "nix_cores=$NIX_CORES"
    echo "print_build_logs=$NIX_PRINT_BUILD_LOGS"
    echo "build_timings=$NIX_BUILD_TIMINGS"
    echo "keep_inputs=$NIX_KEEP_INPUTS"
    echo "active_power_mode=$(benchmark_power_mode)"
    echo "required_power_mode=${BENCHMARK_REQUIRED_POWER_MODE:-unlocked}"
    pmset -g therm 2> /dev/null | sed 's/^/thermal_/' || true
    echo "nix=$(nix --version)"
    nix config show \
        --option sandbox "$NIX_SANDBOX" \
        --option substitute "$NIX_SUBSTITUTE" \
        --option max-jobs "$NIX_MAX_JOBS" \
        --option cores "$NIX_CORES" 2> /dev/null |
        grep -E '^(allowed-impure-host-deps|build-poll-interval|cores|extra-platforms|max-jobs|max-silent-time|sandbox|sandbox-fallback|sandbox-paths|substitute|substituters|timeout|trusted-substituters) =' |
        sed 's/^/nix_config_/' || true
} > "$LOGDIR/hardware.txt"
uptime > "$LOGDIR/uptime-before.txt"
ps -axo pid,ppid,etime,%cpu,%mem,state,comm > "$LOGDIR/processes-before.txt"

DEFAULT_STAGES_FILE="$ROOT/scripts/nix-bootstrap-stages.txt"
if [ -n "${STAGES_FILE:-}" ]; then
    cp "$STAGES_FILE" "$LOGDIR/stages.txt"
else
    cp "$DEFAULT_STAGES_FILE" "$LOGDIR/stages.txt"
fi
benchmark_record_harness_files "$LOGDIR/harness-files.tsv" \
    "$ROOT/scripts/guard-build.py" \
    "$ROOT/scripts/benchmark-lib.sh" \
    "$ROOT/scripts/nix-rosetta-paths.sh" \
    "$ROOT/scripts/nix-bootstrap-env.sh" \
    "$ROOT/nix/scripts/darwin/orchestration-host-deps.nix" \
    "$ROOT/scripts/time-nix-e2e.sh" \
    "$ROOT/scripts/record-nix-builds.py" \
    "$LOGDIR/stages.txt"

printf 'index\tstage\tstarted\tended\telapsed_seconds\texit_code\tclient_real_seconds\tclient_user_seconds\tclient_sys_seconds\tclient_max_rss_bytes\toutput_bytes\toutput_paths\tnar_hashes\tlog\n' > "$LOGDIR/stages.tsv"

# Resolve one immutable build plan before starting the clock. Building the
# resulting .drv paths also prevents a changing checkout from mixing revisions.
if ! names=$(awk '
  NF == 0 { next }
  NF != 1 || $1 !~ /^[a-zA-Z0-9_+.-]+$/ || seen[$1]++ { exit 1 }
  { printf "\"%s\" ", $1 }
' "$LOGDIR/stages.txt") || [ -z "$names" ]; then
    echo "expected one unique package name per line in $LOGDIR/stages.txt" >&2
    exit 2
fi

# Renaming a fixed output rebuilds its consumers without changing the
# verified bytes. Both targets can share the first Intel compiler.
tag=
if [ -n "${SEED_FROM:-}" ]; then
    if [ "$MODE" = fresh ]; then
        echo "use MODE=build or MODE=rebuild to reuse a seed" >&2
        exit 2
    fi
    # Read only the generated name. Never source a previous run's log.
    if ! tag=$(awk -F= '
        /^seed_tag=/ {
            if (++count > 1 || $0 !~ /^seed_tag=timing-[0-9]+-[0-9]+$/) exit 1
            print $2
        }
        END { if (!count) exit 1 }
    ' "$SEED_FROM/hardware.txt"); then
        echo "missing or invalid seed tag in $SEED_FROM/hardware.txt" >&2
        exit 2
    fi
elif [ "$MODE" = fresh ]; then
    tag="timing-$(date +%s)-$$"
fi

if [ -n "$tag" ]; then
    case "$SYSTEM" in
        x86_64-darwin | aarch64-darwin) ;;
        *)
            echo "no Darwin bootstrap for $SYSTEM" >&2; exit 2
            ;;
    esac
    echo "seed_tag=$tag" >> "$LOGDIR/hardware.txt"
    source_ref="$FLAKE_REF#lib.freshBootstrapFor"
    select="input \"$SYSTEM\" \"$tag\""
else
    source_ref="$FLAKE_REF#packages.$SYSTEM"
    select=input
fi
nix eval --raw "$source_ref" --apply "
  input:
  let
    packages = $select;
    row = name: name + \"\\t\" + (builtins.getAttr name packages).drvPath + \"\\n\";
  in builtins.concatStringsSep \"\" (map row [ $names ])
" > "$LOGDIR/plan.tsv"

# Keep the build in the foreground. Polling it from the timer used to
# round even a subsecond stage up to a full five-second sleep.
report_progress() {
    start_epoch="$(date +%s)"
    while :; do
        sleep "$CHECK_INTERVAL_SECONDS" &
        delay=$!
        trap 'kill "$delay" 2>/dev/null || true; exit 0' HUP INT TERM
        wait "$delay" || return 0
        running=$(($(date +%s) - start_epoch))
        echo "   still running: stage=$stage elapsed_seconds=$running log=$log"
        echo "heartbeat=$(date -Iseconds) elapsed_seconds=$running" >> "$log"
    done
}

stop_progress() {
    if [ -n "${reporter:-}" ]; then
        kill "$reporter" 2> /dev/null || true
        wait "$reporter" 2> /dev/null || true
        reporter=
    fi
}

# A plain .drv path keeps a recipe alive. The ^* below requests its
# outputs only when their turn comes.
roots=$(mktemp -d "$LOGDIR/roots.XXXXXXXX")
active_drv=
cleanup() {
    stop_progress
    benchmark_stop_monitor
    if [ "$NIX_KEEP_INPUTS" = 0 ]; then
        rm -r "$roots"
    elif [ -n "$active_drv" ]; then
        # A failed or interrupted stage can leave hours of completed
        # prerequisites. Keep only the outputs Nix has registered.
        keep_inputs "inputs-$index" "$active_drv"
    fi
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
set --
while read -r stage drv; do
    set -- "$@" "$drv"
done < "$LOGDIR/plan.tsv"
nix build --offline --max-jobs 0 --out-link "$roots/plan" "$@"

# A collector can keep a recipe but discard a build-only input such as
# yacc. For a later store audit, root the cached outputs before we start
# and each new set after its stage. Never build anything to keep it.
keep_inputs() (
    group=$1
    shift
    nix-store --query --requisites --include-outputs "$@" > "$roots/available"
    awk 'NR == FNR { held[$0] = 1; next } !($0 in held)' \
        "$roots/held" "$roots/available" > "$roots/new"
    test -s "$roots/new" || exit 0
    set --
    while IFS= read -r item; do
        set -- "$@" "$item"
    done < "$roots/new"
    nix build --offline --max-jobs 0 --out-link "$roots/$group" "$@"
    cat "$roots/new" >> "$roots/held"
)
if [ "$NIX_KEEP_INPUTS" = 1 ]; then
    echo "input_roots=$roots" >> "$LOGDIR/hardware.txt"
    echo "keeping build inputs in $roots"
    nix-store --query --requisites "$@" > "$roots/held"
    keep_inputs cached "$@"
fi

# Record cache state before any work. Never delete another build's inputs,
# outputs or derivations to obtain a cold compiler chain.
printf 'stage\tcached\toutput\n' > "$LOGDIR/cache.tsv"
while read -r stage drv; do
    outputs=$(nix-store --query --outputs "$drv")
    test -n "$outputs"
    for output in $outputs; do
        cached=no
        if nix-store --check-validity "$output" > /dev/null 2>&1; then
            cached=yes
        fi
        printf '%s\t%s\t%s\n' "$stage" "$cached" "$output" >> "$LOGDIR/cache.tsv"
        case "$MODE:$cached:$stage" in
            rebuild:no:*)
                echo "build $stage before running a rebuild comparison" >&2
                exit 1
                ;;
            fresh:yes:gcc10-source | fresh:yes:gcc-latest-source | fresh:yes:gnu-hello-nixpkgs-gcc) ;;
            fresh:yes:*)
                echo "unexpected cached output for fresh stage $stage: $output" >&2
                exit 1
                ;;
        esac
    done
done < "$LOGDIR/plan.tsv"

benchmark_require_disk_headroom "$LOGDIR/disk-headroom.tsv" /nix/store
benchmark_wait_for_quiet "$LOGDIR/quiet-wait.tsv"
BENCHMARK_EXPECTED_NIX_BUILD_CLIENTS=1
benchmark_start_monitor "$LOGDIR/workload-monitor.tsv"
index=0
total_start_ns="$(date +%s%N)"
while read -r stage drv; do
    index=$((index + 1))
    log="$LOGDIR/stages/$(printf '%02d' "$index")-$stage.log"
    ref="$drv^*"
    /bin/df -k /nix/store > "$log.disk-before.txt"
    benchmark_record_memory_state "$log.memory-before.txt"

    echo "== [$index] $stage =="
    echo "   log: $log"

    set -- nix build "$ref" --out-link "$roots/stage-$index" \
        --option sandbox "$NIX_SANDBOX" --option substitute "$NIX_SUBSTITUTE" \
        --option max-jobs "$NIX_MAX_JOBS" --option cores "$NIX_CORES"
    if [ "$MODE" = rebuild ]; then set -- "$@" --rebuild; fi
    if [ "$NIX_PRINT_BUILD_LOGS" = 1 ]; then set -- "$@" --print-build-logs; fi
    started="$(date -Iseconds)"
    {
        echo "started=$started"
        echo "stage=$stage"
        echo "ref=$ref"
        echo "command=$*"
    } > "$log"
    # Keep time(1) next to Nix so the client figures exclude the observer.
    set -- /usr/bin/time -l -o "$log.client" "$@"
    if [ "$NIX_BUILD_TIMINGS" = 1 ]; then
        set -- python3 "$ROOT/scripts/record-nix-builds.py" "$log.builds.tsv" "$@"
    fi
    report_progress &
    reporter=$!
    active_drv=$drv
    rc=0
    start_ns="$(date +%s%N)"
    "$@" >> "$log" 2>&1 || rc=$?
    end_ns="$(date +%s%N)"
    ended="$(date -Iseconds)"
    stop_progress
    benchmark_record_memory_state "$log.memory-after.txt"
    /bin/df -k /nix/store > "$log.disk-after.txt"
    # Nix retains daemon-side builder logs.  Export the selected derivation's
    # log after stopping the clock so log transport and disk I/O do not perturb
    # the default timing measurement.
    nix log "$drv" > "$log.builder" 2>&1 || true
    elapsed="$(awk -v start="$start_ns" -v end="$end_ns" 'BEGIN { printf "%.9f", (end - start) / 1000000000 }')"
    client_real="$(awk '/ real .* user .* sys/ { value=$1 } END { print value }' "$log.client")"
    client_user="$(awk '/ real .* user .* sys/ { value=$3 } END { print value }' "$log.client")"
    client_sys="$(awk '/ real .* user .* sys/ { value=$5 } END { print value }' "$log.client")"
    client_rss="$(awk '/maximum resident set size/ { value=$1 } END { print value }' "$log.client")"
    output_paths=
    output_bytes=0
    nar_hashes=
    if [ "$rc" -eq 0 ]; then
        while IFS= read -r out_path; do
            [ -n "$out_path" ] || continue
            path_bytes="$(du -sk "$out_path" | awk '{ print $1 * 1024 }')"
            output_bytes=$((output_bytes + path_bytes))
            path_hash="$(nix hash path "$out_path")"
            if [ -n "$output_paths" ]; then
                output_paths="$output_paths,$out_path"
                nar_hashes="$nar_hashes,$path_hash"
            else
                output_paths="$out_path"
                nar_hashes="$path_hash"
            fi
        done << EOF
$(nix-store -q --outputs "$drv")
EOF
    fi
    {
        echo "ended=$ended"
        echo "exit_code=$rc"
        echo "elapsed_seconds=$elapsed"
    } >> "$log"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$index" "$stage" "$started" "$ended" "$elapsed" "$rc" \
        "${client_real:-}" "${client_user:-}" "${client_sys:-}" "${client_rss:-}" \
        "$output_bytes" "$output_paths" "$nar_hashes" "$log" >> "$LOGDIR/stages.tsv"

    if [ "$rc" -ne 0 ]; then
        echo "stage failed: $stage (exit $rc)" >&2
        echo "log: $log" >&2
        tail -n 80 "$log" >&2 || true
        exit "$rc"
    fi
    active_drv=
    if [ "$NIX_KEEP_INPUTS" = 1 ]; then keep_inputs "inputs-$index" "$drv"; fi
done < "$LOGDIR/plan.tsv"

total_end_ns="$(date +%s%N)"
{
    echo "ended=$(date -Iseconds)"
    awk -v start="$total_start_ns" -v end="$total_end_ns" \
        'BEGIN { printf "total_elapsed_seconds=%.9f\n", (end - start) / 1000000000 }'
    echo "stage_count=$index"
} >> "$LOGDIR/hardware.txt"
pmset -g therm > "$LOGDIR/thermal-after.txt" 2>&1 || true
uptime > "$LOGDIR/uptime-after.txt"
ps -axo pid,ppid,etime,%cpu,%mem,state,comm > "$LOGDIR/processes-after.txt"
benchmark_stop_monitor

quality_rc=0
if ! benchmark_assess_monitor "$LOGDIR/workload-monitor.tsv" "$LOGDIR/workload-quality.txt"; then
    quality_rc=75
fi

echo "logs: $LOGDIR"
echo "summary: $LOGDIR/stages.tsv"
if [ "$quality_rc" -ne 0 ]; then
    echo "measurement rejected: monitored background activity exceeded the acceptance limit" >&2
    echo "quality: $LOGDIR/workload-quality.txt" >&2
    exit "$quality_rc"
fi
