#!/bin/sh
# Record the first search that reaches each Apple program. Keep the
# wrapper's output away from the diagnostics checked by the recipe.
set -eu
: "${hostPaths:?}"
trace="$PWD/.host-calls"
# Once Coreutils is available the builder has no access to Apple's
# copies of these commands. Follow the same rule when setting up a trace.
bin="${coreutils:-}/bin"
"$bin/mkdir" "$trace"
for tool in $hostPaths; do
    case "$tool" in /bin/sh | /bin/bash | /usr/lib/*) continue ;; esac
    wrapper="$trace/${tool##*/}"
    "$bin/cat" > "$wrapper" << EOF
#!/bin/sh
if [ ! -e "$wrapper.used" ]; then
    printf '%s\n' "\${step:-builder}" > "$wrapper.used"
fi
exec "$tool" "\$@"
EOF
    "$bin/chmod" +x "$wrapper"
done

# The manifest builder sets step before starting each script.
export step
# shellcheck disable=SC1090
. "$1"
for marker in "$trace"/*.used; do
    [ -f "$marker" ] || continue
    read -r first < "$marker"
    file=${marker##*/}
    echo "host ${file%.used} ${first##*/}"
done
