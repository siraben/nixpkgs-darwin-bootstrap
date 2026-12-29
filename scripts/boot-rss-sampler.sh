#!/bin/sh
# Sum RSS across the running build once per interval. Darwin time -l
# reports the largest single process, so it misses overlapping workers.
set -u
root=$1
dir=$2
interval=${3:-1}
out="$dir/rss-samples.tsv"
[ -f "$out" ] || printf 'epoch\tstep\ttree_rss_kib\tnprocs\n' > "$out"
trap 'if [ -n "${delay:-}" ]; then kill "$delay" 2>/dev/null; fi; exit 0' HUP INT TERM
while kill -0 "$root" 2> /dev/null; do
    IFS= read -r step < "$dir/current" || step='?'
    /bin/ps -A -o pid=,ppid=,rss= | /usr/bin/awk -v root="$root" -v step="$step" -v now="$(date +%s)" '
    { ppid[$1] = $2; rss[$1] = $3; pids[NR] = $1 }
    END {
      tot = 0; n = 0
      for (i in pids) {
        p = pids[i]; q = p; hops = 0
        while (q != "" && q != root && q > 1 && hops < 64) { q = ppid[q]; hops++ }
        if (q == root) { tot += rss[p]; n++ }
      }
      printf "%s\t%s\t%d\t%d\n", now, step, tot, n
    }' >> "$out"
    sleep "$interval" &
    delay=$!
    wait "$delay"
    delay=
done
