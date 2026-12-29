#!/bin/sh
# Run against the real M2-Planet and TinyCC builds from an empty test dir.
set -eu
split=$1
printf 'CODE\n<\nX<\n<Y\n:HEX2_data\n:__call_at_exit\n:ELF_data\nDATA' > input
printf 'CODE\nX<\n<Y\n:HEX2_data\n:__call_at_exit\n:ELF_data\nDATA' > clean.expected
"$split" --clean-mescc < input > clean
cmp clean.expected clean
printf 'CODE\nX<\n<Y\n' > code.expected
printf ':__call_at_exit\nDATA\n' > data.expected
for section in code data; do
  "$split" "--$section" --split-label :__call_at_exit < clean > "$section"
  cmp "$section.expected" "$section"
done
printf ':ELF_data\nDATA\n' > data.expected
"$split" --data --split-label :ELF_data < clean > data
cmp data.expected data
printf 'code\n:ELF_data' > input
"$split" --code < input > code
printf 'code\n' > code.expected
cmp code.expected code
if "$split" --data --split-label </dev/null 2>/dev/null; then
  echo "m1-split accepted a missing argument" >&2
  exit 1
fi
