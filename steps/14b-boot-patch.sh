#!/bin/sh
## 14b-boot-patch — build the chain's minimal unified-diff applier.
##
## The shell track needs committed patch files before TinyCC exists
## (step 22), so this tool is written in the M2-Planet C subset and is
## compiled immediately after the stage0 tool set is complete.  It
## supports the unified-diff subset used by this repo's committed
## patches: modify existing files, `-pN`, `-d DIR`, stdin/file input,
## and idempotent reapplication.
##
## Runs:     M2-darwin (step 08), M1 (step 12), hex2 (step 13),
##           macho-patcher (step 06); Apple dd, chmod, install, grep,
##           cmp, printf for orchestration and checks.
## Inputs:   sources/tools/boot-patch.c plus M2libc full stdio/stdlib/
##           string support.
## Outputs:  target/bin/boot-patch.
## Verifies: smoke test applies a small `-p1 -d DIR` patch and proves
##           re-running the same patch is a no-op.
## Trust:    translation and layout by chain-built tools.  From step 22
##           onward, committed source patches use this binary instead
##           of host /usr/bin/patch.
set -eu

/bin/sh "$ROOT/scripts/build-m2-tool.sh" boot-patch "$SOURCES/tools/boot-patch.c"

work="$TARGET/work/boot-patch"
tmp="$work/smoke"
mkdir -p "$tmp"
printf 'one\nold\nthree\n' > "$tmp/file.txt"
cat > "$tmp/change.diff" <<'DIFF'
--- a/file.txt
+++ b/file.txt
@@ -1,3 +1,3 @@
 one
-old
+new
 three
DIFF

"$TARGET/bin/boot-patch" -p1 -d "$tmp" < "$tmp/change.diff" > "$tmp/patch.stdout"
grep -qx 'new' "$tmp/file.txt"
cp "$tmp/file.txt" "$tmp/once.txt"
"$TARGET/bin/boot-patch" -p1 -d "$tmp" < "$tmp/change.diff" > "$tmp/repatch.stdout"
cmp -s "$tmp/file.txt" "$tmp/once.txt" \
  || { echo "14b: boot-patch reapplication changed output" >&2; exit 1; }

echo "boot-patch built at $TARGET/bin/boot-patch (chain-built, no host patch)"
