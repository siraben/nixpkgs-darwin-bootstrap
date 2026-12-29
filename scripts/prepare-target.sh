#!/bin/sh
# Only reset directories created by this driver. An empty directory is safe
# to adopt. A pre-marker build can be resumed, but never implicitly erased.
set -eu
mode=$1
dir=$2
marker=.darwin-bootstrap-target
case "$mode" in reset | resume | remove) ;; *) exit 2 ;; esac
case "$dir" in /*) ;; *) dir=$PWD/$dir ;; esac
while [ "$dir" != / ] && [ "${dir%/}" != "$dir" ]; do dir=${dir%/}; done
case "$dir" in / | */. | */..)
    echo "unsafe TARGET: $dir" >&2; exit 2
    ;;
esac
if [ -L "$dir" ]; then
    echo "TARGET is a symlink: $dir" >&2
    exit 2
fi

if [ -d "$dir" ]; then
    if [ -f "$dir/$marker" ] && [ ! -L "$dir/$marker" ] &&
        [ "$(cat "$dir/$marker")" = "darwin-bootstrap-v1" ]; then
        if [ "$mode" != resume ]; then rm -rf -- "$dir"; fi
    elif [ "$mode" = resume ]; then
        root=$(cd -- "$(dirname -- "$0")/.." && pwd)
        cmp -s "$dir/bin/hex0" "$root/seed/hex0-amd64-darwin" || {
            echo "no bootstrap to resume at $dir" >&2
            exit 2
        }
    elif ! rmdir "$dir" 2> /dev/null; then
        echo "refusing to clear unmarked TARGET: $dir (choose a new or empty directory)" >&2
        exit 2
    fi
elif [ "$mode" = resume ]; then
    echo "no bootstrap to resume at $dir" >&2
    exit 2
fi
if [ "$mode" = reset ]; then
    mkdir -p "$dir"
    printf '%s\n' darwin-bootstrap-v1 > "$dir/$marker"
fi
