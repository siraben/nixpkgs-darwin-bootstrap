#!/bin/sh
# Run against the M2-Planet and TinyCC builds in an empty directory.
set -eu
split=$1
printf 'CODE\n<\n:ELF_data_more\n:ELF_data\n:HEX2_data\nFIRST' > first.M1
printf 'OTHER\n:ELF_data\n:HEX2_data\nSECOND\n' > second.M1
printf 'CODE\n:ELF_data_more\nOTHER\n' > code.expected
printf 'FIRST\nSECOND\n' > data.expected
"$split" --merge first.M1 second.M1 > combined
for section in code data; do
    "$split" "--$section" < combined > "$section"
    cmp "$section.expected" "$section"
done
if "$split" --merge code.expected > /dev/null 2>&1; then
    echo "m1-split accepted a missing boundary" >&2
    exit 1
fi
