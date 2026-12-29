# shellcheck shell=sh
# Optional observers for build.sh. Both reports use the same invocation
# of time, including installation and signing. Only successful steps
# enter the local summary. The benchmark also records failed attempts.

start_metrics() {
    summary=${BOOT_METRICS_DIR:-$TARGET/metrics}
    logs=${BOOT_TIMING_DIR:-$BOOT_TIMINGS_FILE.d}
    case "$summary" in /*) ;; *) summary=$PWD/$summary ;; esac
    case "$logs" in /*) ;; *) logs=$PWD/$logs ;; esac
    if [ "$BOOT_METRICS" = 1 ]; then
        mkdir -p "$summary"
        if [ ! -f "$summary/steps.tsv" ]; then
            printf 'step\twall_s\tuser_s\tsys_s\tmax_rss_kib\tpeak_footprint_kib\n' > "$summary/steps.tsv"
        fi
        echo init > "$summary/current"
        /bin/sh "$ROOT/scripts/boot-rss-sampler.sh" $$ "$summary" < /dev/null > /dev/null 2>&1 &
        sampler=$!
        trap 'kill "$sampler" 2>/dev/null || true; wait "$sampler" 2>/dev/null || true' EXIT
    fi
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
        mkdir -p "$(dirname "$BOOT_TIMINGS_FILE")" "$logs"
        printf 'index\tstage\tstarted\tended\telapsed_seconds\texit_code\treal_seconds\tuser_seconds\tsys_seconds\tmax_rss_bytes\tmajor_faults\tminor_faults\tfs_inputs\tfs_outputs\ttime_log\n' > "$BOOT_TIMINGS_FILE"
    fi
}

measure_step() (
    number=$1
    stage=$2
    shift 2
    report=$logs/$stage.time
    if [ "$BOOT_METRICS" = 1 ]; then
        echo "$stage" > "$summary/current"
        report=$summary/$stage.time
    fi
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
        started=$(date -Iseconds)
        start_ns=$(date +%s%N)
    fi
    status=0
    (cd "$ROOT" && /usr/bin/time -l -o "$report" "$@") || status=$?
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
        end_ns=$(date +%s%N)
        ended=$(date -Iseconds)
        if [ "$report" != "$logs/$stage.time" ]; then
            cp "$report" "$logs/$stage.time"
        fi
    fi

    # Darwin reports bytes. Read the entire report once, including when
    # time has prefixed a diagnostic for a failed command.
    read -r wall user kernel rss footprint major minor inputs outputs elapsed << EOF
$(awk -v start="${start_ns:-0}" -v end="${end_ns:-0}" '
    / real .* user .* sys/    { wall = $1; user = $3; kernel = $5 }
    /maximum resident set/    { rss = $1 }
    /peak memory footprint/   { footprint = $1 }
    /page faults/             { major = $1 }
    /page reclaims/           { minor = $1 }
    /block input operations/  { inputs = $1 }
    /block output operations/ { outputs = $1 }
    END {
        if (wall == "" || rss == "") exit 1
        printf "%s %s %s %s %.0f %d %d %d %d %.9f\n",
            wall, user, kernel, rss, footprint, major, minor, inputs, outputs,
            (end - start) / 1000000000
    }
' "$report")
EOF
    if [ -z "$elapsed" ]; then
        echo "cannot read timing report $report" >&2
        if [ "$status" -ne 0 ]; then exit "$status"; fi
        exit 1
    fi
    if [ -n "$BOOT_TIMINGS_FILE" ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$number" "$stage" "$started" "$ended" "$elapsed" "$status" \
            "$wall" "$user" "$kernel" "$rss" "$major" "$minor" "$inputs" "$outputs" \
            "$logs/$stage.time" >> "$BOOT_TIMINGS_FILE"
    fi
    if [ "$status" -ne 0 ]; then exit "$status"; fi
    if [ "$BOOT_METRICS" = 1 ]; then
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$stage" "$wall" "$user" "$kernel" \
            "$((rss / 1024))" "$((footprint / 1024))" >> "$summary/steps.tsv"
        printf '   %ss wall, max RSS %s MiB\n' "$wall" "$((rss / 1048576))"
    fi
)
