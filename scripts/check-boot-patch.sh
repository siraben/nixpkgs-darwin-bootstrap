#!/bin/sh
# Exercise the same patch syntax in the M2 and Nix builds.
set -eu
patch=$1
mkdir -p source
printf 'first\nold\nlast\n' > source/file
cp source/file original
printf 'first\nnew\nlast\nextra\n' > expected
cat > edit << 'DIFF'
--- a/file.orig
+++ b/file
@@ -1,3 +1,4 @@
 first
-old
+new
 last
+extra
DIFF
"$patch" -p1 -d source < edit
cmp source/file expected
"$patch" -s -p1 -d source edit
cmp source/file expected

# A truncated hunk must fail before the target is opened for writing.
printf '%s\n' '--- a/file' '+++ b/file' '@@ -1 +1 @@' '-first' > broken
if "$patch" -p1 -d source broken > log 2>&1; then
    echo "boot-patch accepted a truncated hunk" >&2
    exit 1
fi
cmp source/file expected

"$patch" -s -R -p1 -d source edit
cmp source/file original
