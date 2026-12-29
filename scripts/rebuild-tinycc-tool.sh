#!/bin/sh
# The driver can be using this very tool to link its successor. Publish
# a separate, complete executable only once linking has succeeded.
set -eu
tool=$1
case "$tool" in
  boot-ar|m1-split|select-members|ctor-table|macho-layout|synth-inject) ;;
  *) exit 2 ;;
esac
src="$SOURCES/tools/$tool.c"
if [ "$tool" = m1-split ]; then src="$SOURCES/tools/m1-split-tcc.c"; fi
work="$TARGET/work/hosted-$tool"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
"$TARGET/bin/tcc-darwin-cc" "$src" -o "$tool"
test -x "$tool"
mv -f "$tool" "$TARGET/bin/$tool"
