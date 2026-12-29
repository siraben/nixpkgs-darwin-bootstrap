#!/bin/sh
# Run in an empty directory against either the fixed or hosted tools.
set -eu
bin=$1
template=$2

printf 'object\n' > a.o
printf 'another' > long-member-name-for-ar.o
"$bin/boot-ar" cr test.a a.o long-member-name-for-ar.o
"$bin/boot-ar" t test.a > members
printf 'a.o\nlong-member-name-for-ar.o\n' > expected
cmp expected members
mkdir extracted
(cd extracted && "$bin/boot-ar" -x ../test.a)
cmp a.o extracted/a.o
cmp long-member-name-for-ar.o extracted/long-member-name-for-ar.o
# A truncated member and an invalid name must fail before extraction.
for name in '#1/99' '../not-a-member'; do
    printf '!<arch>\n%-16s%-12s%-6s%-6s%-8s%-10s\140\nxx' \
        "$name" 0 0 0 644 2 > invalid.a
    if (cd extracted && "$bin/boot-ar" -x ../invalid.a) 2>/dev/null; then
        echo "boot-ar accepted a malformed member" >&2
        exit 1
    fi
    test ! -e not-a-member
done

# The second member requires the first. Ignore the duplicate definition and
# an unused object whose own dependencies must never enter the link.
printf 'U\tfirst\nD\tfixed\n' > object
printf 'D\tlater\nU\tfixed\n' > a
printf 'D\tfirst\nU\tlater\n' > b
printf 'D\tfirst\nU\tunused\n' > c
printf 'D\tfixed\nD\tunused\n' > d
printf 'O\tobject\nM\ta\nM\tb\nM\tc\nM\td\n' > manifest
"$bin/select-members" < manifest > selected
printf '1\n0\n' > expected
cmp expected selected
if printf 'M\tmissing\n' | "$bin/select-members" 2>/dev/null; then exit 1; fi

printf ':_GLOBAL__sub_I_a\n:x\n:_GLOBAL__sub_I_a\n' > ct1
printf ':p_GLOBAL__sub_I_b junk\n' > ct2
"$bin/ctor-table" ct1 ct2 > ct
printf '&_GLOBAL__sub_I_a\n!0x00 !0x00 !0x00 !0x00\n&p_GLOBAL__sub_I_b\n!0x00 !0x00 !0x00 !0x00\n' > expected
cmp expected ct
if "$bin/ctor-table" missing 2>/dev/null; then exit 1; fi

printf ':mysym\n!0x01 !0x02\t!0x03\n&mysym_plus_2>base\n' > symbols.M1
"$bin/synth-inject" symbols.M1 > injected
printf ':mysym\n!0x01\n!0x02\n:mysym_plus_2\n!0x03\n&mysym_plus_2>base\n' > expected
cmp expected injected
"$bin/synth-inject" injected > again
cmp expected again

# A full template must round-trip. Reject bad alignment and negative sizes.
size=$(printf 'DATA_VMADDR=E00000 DATA_END=2E00000\n' |
    "$bin/macho-layout" "$template" header.hex2)
test "$size" = 41943040
cmp "$template" header.hex2
for meta in '610001 DATA_END=610002' '610000 DATA_END=600000' 'X DATA_END=1'; do
    if printf 'DATA_VMADDR=%s\n' "$meta" |
        "$bin/macho-layout" "$template" bad.hex2 2>/dev/null; then exit 1; fi
done
