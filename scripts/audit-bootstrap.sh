#!/usr/bin/env bash
# Record the seed replays, shell recipes and Nix derivations. Checking
# the plan cannot tell us which programs ran during a build.

set -euo pipefail

TOOL_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
ROOT="${AUDIT_ROOT:-$TOOL_ROOT}"
AUDIT_GIT_TREE="${AUDIT_GIT_TREE:-HEAD}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUTPUT_DIR="${OUTPUT_DIR:-/private/tmp/nixpkgs-darwin-bootstrap-audit-$STAMP}"
SYSTEM="${SYSTEM:-x86_64-darwin}"
FLAKE_REF="${FLAKE_REF:-.}"

usage() {
    cat << 'EOF'
usage: audit-bootstrap.sh [options]
  --root DIR       repository worktree to audit
  --out DIR        audit bundle destination
  --git-tree TREE  Git tree or INDEX used for committed-blob checks
  --system SYSTEM  Nix system used for stage evaluation
  --flake-ref REF  flake reference used for stage evaluation
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --root)
            ROOT="$2"; shift 2
            ;;
        --out)
            OUTPUT_DIR="$2"; shift 2
            ;;
        --git-tree)
            AUDIT_GIT_TREE="$2"; shift 2
            ;;
        --system)
            SYSTEM="$2"; shift 2
            ;;
        --flake-ref)
            FLAKE_REF="$2"; shift 2
            ;;
        -h | --help)
            usage; exit 0
            ;;
        *)
            echo "unknown argument: $1" >&2
            usage >&2; exit 2
            ;;
    esac
done

ROOT="$(cd -- "$ROOT" && pwd)"
tmp_dir="$(mktemp -d /private/tmp/nixpkgs-darwin-bootstrap-audit-tmp.XXXXXX)"
trap 'rm -rf -- "$tmp_dir"' EXIT

mkdir -p "$OUTPUT_DIR/derivations" "$OUTPUT_DIR/closures"
cp "$ROOT/scripts/trust-policy.tsv" "$OUTPUT_DIR/trust-policy.tsv"

failures=0
fail() {
    echo "FAIL: $*" | tee -a "$OUTPUT_DIR/failures.txt" >&2
    failures=$((failures + 1))
}

{
    echo "started=$(date -Iseconds)"
    echo "commit=$(git -C "$ROOT" rev-parse HEAD)"
    echo "describe=$(git -C "$ROOT" describe --always --dirty)"
    echo "system=$SYSTEM"
    echo "flake_ref=$FLAKE_REF"
    echo "audit_root=$ROOT"
    echo "audit_git_tree=$AUDIT_GIT_TREE"
    echo "uname=$(uname -a)"
    echo "macos=$(sw_vers -productVersion) build=$(sw_vers -buildVersion)"
    echo "nix=$(nix --version)"
    echo "cpu=$(sysctl -n machdep.cpu.brand_string)"
    echo "model=$(sysctl -n hw.model)"
    echo "mem_bytes=$(sysctl -n hw.memsize)"
} > "$OUTPUT_DIR/environment.txt"
git -C "$ROOT" status --short > "$OUTPUT_DIR/git-status.txt"

printf 'path\tbytes\tsha256\tfile_type\n' > "$OUTPUT_DIR/seeds.tsv"
printf 'assembler\ttarget\tresult\n' > "$OUTPUT_DIR/seed-replays.tsv"
: > "$OUTPUT_DIR/seed-macho-header.txt"
: > "$OUTPUT_DIR/seed-load-commands.txt"
for arch in amd64 aarch64; do
    seed="$ROOT/seed/hex0-$arch-darwin"
    expected=4096
    if [ "$arch" = aarch64 ]; then expected=34656; fi
    if [ ! -f "$seed" ] || [ "$(/usr/bin/stat -f %z "$seed")" != "$expected" ]; then
        fail "$arch seed is missing or has unexpected size"
        continue
    fi
    if ! /bin/sh "$ROOT/scripts/verify-seed.sh" "$seed.sha256" "$seed"; then
        fail "$arch seed did not match its pin, skipped execution"
        continue
    fi
    type="$(/usr/bin/file -b "$seed" | tr '\t' ' ')"
    printf '%s\t%s\t%s\t%s\n' "${seed#"$ROOT/"}" "$expected" "$(cat "$seed.sha256")" "$type" >> "$OUTPUT_DIR/seeds.tsv"
    otool -hv "$seed" >> "$OUTPUT_DIR/seed-macho-header.txt"
    otool -l "$seed" >> "$OUTPUT_DIR/seed-load-commands.txt"
    if [ "$arch" = aarch64 ] && [ "$(sysctl -in hw.optional.arm64)" != 1 ]; then
        printf 'aarch64\t-\tunsupported-host\n' >> "$OUTPUT_DIR/seed-replays.tsv"
        continue
    fi
    for target in amd64 aarch64; do
        assembled="$tmp_dir/$arch-to-$target"
        if "$seed" "$ROOT/nix/hex0/hex0-$target-darwin.hex0" "$assembled" &&
            cmp "$ROOT/seed/hex0-$target-darwin" "$assembled"; then
            printf '%s\t%s\tmatch\n' "$arch" "$target" >> "$OUTPUT_DIR/seed-replays.tsv"
        else
            fail "$arch assembler failed to reproduce $target"
        fi
    done
done

# Both grep tools return 1 for no matches. An unreadable input or a
# failed search must stop the audit instead of producing an empty report.
search() {
    "$@" || [ "$?" -eq 1 ]
}

# Git can expand an LFS pointer on checkout. Nix reads the Git blob.
# Inspect both representations, including the selected tree's own files.
pointer='^version https://git-lfs\.github\.com/spec/'
search rg --no-config -l "$pointer" "$ROOT/nix/hex0/sources" > "$OUTPUT_DIR/lfs-pointers.txt"
if [ -s "$OUTPUT_DIR/lfs-pointers.txt" ]; then
    fail "Git LFS pointer files are present in the materialized stage0 worktree"
fi
if [ "$AUDIT_GIT_TREE" = INDEX ]; then
    tree=--cached
else
    tree=$(git -C "$ROOT" rev-parse --verify --end-of-options "$AUDIT_GIT_TREE^{tree}")
fi
search git -C "$ROOT" grep -l -e "$pointer" "$tree" -- nix/hex0/sources > "$OUTPUT_DIR/git-blob-lfs-pointers.txt"
if [ -s "$OUTPUT_DIR/git-blob-lfs-pointers.txt" ]; then
    fail "committed stage0 Git blobs are LFS pointers and fail through a clean git flake source"
fi

if [ -d "$ROOT/tarballs" ]; then
    if ! sh "$ROOT/scripts/fetch-sources.sh" --verify > "$OUTPUT_DIR/tarballs.txt" 2>&1; then
        fail "one or more shell-track tarballs failed hash verification"
    fi
else
    echo "tarballs directory absent; source fetch verification not run" > "$OUTPUT_DIR/tarballs.txt"
fi

{
    find "$ROOT"/steps "$ROOT"/scripts "$ROOT"/nix "$ROOT"/sources -type f \
        ! -path '*/vendor/*' \
        ! -path '*/scripts/impure/*' \
        ! -path '*/scripts/stage0/legacy/*' \
        ! -name 'audit-bootstrap.sh' \
        ! -name 'time-nix-e2e.sh' \
        ! -name 'time-nix-suite.sh' \
        ! -name 'time-shell-e2e.sh' \
        ! -name 'benchmark-lib.sh' \
        ! -name 'collect-gcc46-provenance.py' \
        ! -name 'summarize-process-snapshots.py' \
        ! -name 'summarize-system-state.py' \
        ! -name 'summarize-timings.py' \
        -print
    printf '%s\n' "$ROOT/build.sh" "$ROOT/default.nix" "$ROOT/flake.nix"
} | LC_ALL=C sort -u > "$OUTPUT_DIR/active-files.txt"

# Record one digest per local patch. The shell tree links to several
# Nix patches, so count regular files only and keep paths relative.
sources=()
patches=()
while IFS= read -r source; do
    sources+=("$source")
    case "$source" in
        *.patch) patches+=("${source#"$ROOT"/}") ;;
    esac
done < "$OUTPUT_DIR/active-files.txt"
if [ "${#patches[@]}" -eq 0 ]; then
    fail "no local patches found"
    exit 1
fi
(
    cd "$ROOT"
    shasum -a 256 "${patches[@]}"
) > "$OUTPUT_DIR/patches.sha256"

# A port can remove an invocation of a host tool. Keep those lines
# available for review without counting them as calls in the result.
scan=(rg --no-config --sort path -n --with-filename --no-heading)
host_pattern='(/usr/bin/(cc|c\+\+|clang|gcc|as|ld|ar|ranlib|awk|perl|python3?|patch|sed)|(^|[^A-Za-z0-9_])(GCC_MODERN_HOST_(CC|CXX)|GCC46_BOOTSTRAP_(HOST_CC|MACHO_CC)|host_compiler|wrapper_host_(cc|cxx|ld))([^A-Za-z0-9_]|$))'
search "${scan[@]}" "$host_pattern" "${sources[@]}" > "$tmp_dir/host-tools"
deleted='[.]patch:[0-9]+:-'
search grep -E "$deleted" "$tmp_dir/host-tools" > "$OUTPUT_DIR/removed-host-tools.txt"
search grep -Ev "$deleted" "$tmp_dir/host-tools" > "$OUTPUT_DIR/host-tool-candidates.txt"

source_transform_pattern='(perl .*-[0-9]*p|python[0-9]* .*patch|awk .*(:ELF_data|:HEX2_data|symbol)|sed -i|patch -p|BOOT_PATCH)'
search "${scan[@]}" "$source_transform_pattern" "${sources[@]}" > "$OUTPUT_DIR/semantic-transform-candidates.txt"

{
    search rg --no-config -n 'GCC_MODERN_(HOST_|(INPUT|WRAPPER)_HOST_)|host_compiler|host_source_compile' \
        "$ROOT/nix/scripts/gcc-modern" "$ROOT/nix/gcc-modern"
    search rg --no-config -n 'GCC46_BOOTSTRAP_(HOST_CC|MACHO_CC)|host_compile_source|GCC46_CXX_REUSE_ALL_GCC_OBJECTS' \
        "$ROOT/nix/scripts/gcc-4.6" "$ROOT/nix/gcc-4.6" "$ROOT/sources/gcc46-scripts" \
        "$ROOT"/scripts/build-gcc46*.sh
} > "$OUTPUT_DIR/rejected-gcc-inputs.txt"
if [ -s "$OUTPUT_DIR/rejected-gcc-inputs.txt" ]; then
    fail "GCC exposes host compilation or object reuse. See rejected-gcc-inputs.txt"
fi

steps=()
while read -r name _; do
    case "$name" in '' | '#'*) continue ;; esac
    steps+=("steps/$name.sh")
done < "$ROOT/steps/manifest"
if [ "${#steps[@]}" -eq 0 ]; then
    echo "empty shell manifest" >&2
    exit 1
fi
(
    cd "$ROOT"
    shasum -a 256 "${steps[@]}"
) | awk '
    BEGIN { OFS = "\t"; print "index", "stage", "script", "sha256" }
    { name = $2; sub(/^steps\//, "", name); sub(/\.sh$/, "", name); print NR, name, $2, $1 }
' > "$OUTPUT_DIR/shell-stages.tsv"

# Resolve all stages from one evaluation and one store snapshot.
bundle=$(cd "$OUTPUT_DIR" && pwd)
(cd "$ROOT" && python3 "$TOOL_ROOT/scripts/collect-nix-stages.py" "$bundle" "$SYSTEM" "$FLAKE_REF")

{
    echo "completed=$(date -Iseconds)"
    echo "failure_count=$failures"
    echo "local_patch_count=${#patches[@]}"
    echo "host_candidate_count=$(wc -l < "$OUTPUT_DIR/host-tool-candidates.txt" | tr -d ' ')"
    echo "semantic_transform_candidate_count=$(wc -l < "$OUTPUT_DIR/semantic-transform-candidates.txt" | tr -d ' ')"
    echo "shell_stage_count=$(($(wc -l < "$OUTPUT_DIR/shell-stages.tsv") - 1))"
    echo "nix_stage_count=$(($(wc -l < "$OUTPUT_DIR/nix-stages.tsv") - 1))"
} > "$OUTPUT_DIR/summary.txt"

echo "audit bundle: $OUTPUT_DIR"
cat "$OUTPUT_DIR/summary.txt"
if [ "$failures" -ne 0 ]; then
    exit 1
fi
