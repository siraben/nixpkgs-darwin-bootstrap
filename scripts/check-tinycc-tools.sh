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
    if (cd extracted && "$bin/boot-ar" -x ../invalid.a) 2> /dev/null; then
        echo "boot-ar accepted a malformed member" >&2
        exit 1
    fi
    test ! -e not-a-member
done

# The third member needs the second. Keep the empty first member in
# the count and ignore the duplicate definition and its dependencies.
{
    printf 'U\tfirst\nD\tfixed\n'
    printf 'M\nM\nD\tlater\nU\tfixed\n'
    printf 'M\nD\tfirst\nU\tlater\n'
    printf 'M\nD\tfirst\nU\tunused\n'
    printf 'M\nD\tfixed\nD\tunused\n'
} | "$bin/select-members" > selected
printf '2\n1\n' > expected
cmp expected selected
if printf 'M\nD\tpartial' | "$bin/select-members" 2> /dev/null; then exit 1; fi

printf ':_GLOBAL__sub_I_a\n:x\n:_GLOBAL__sub_I_a\n' > ct1
printf ':p_GLOBAL__sub_I_b junk\n' > ct2
"$bin/ctor-table" ct1 ct2 > ct
printf '&_GLOBAL__sub_I_a\n!0x00 !0x00 !0x00 !0x00\n&p_GLOBAL__sub_I_b\n!0x00 !0x00 !0x00 !0x00\n' > expected
cmp expected ct
if "$bin/ctor-table" missing 2> /dev/null; then exit 1; fi

# A reference in one object can address a byte inside another. Both
# forms of comment must disappear before they affect the layout.
cat > symbols.M1 << 'M1'
# discard :fake !0xff
:table
!0x01 !0x02 ; discard !0xfe
!0x03
&table_plus_2>table
:ELF_data
!0xab
M1
"$bin/m1-to-hex2" symbols.M1 > symbols.hex2 2> layout
printf ':table\n01\n02\n:table_plus_2\n03\n&table_plus_2>table\n:ELF_data\nAB\n' > expected
# The seven bytes of code start at 0x600400. Padding brings data to 0x610000.
test "$(grep -c '^00$' symbols.hex2)" -eq $((0x610000 - 0x600400 - 7))
grep -v '^00$' symbols.hex2 > code
cmp expected code
printf 'DATA_VMADDR=610000 DATA_END=610001\n' > expected
cmp expected layout
printf '!0xzz\n:ELF_data\n' > invalid.M1
if "$bin/m1-to-hex2" invalid.M1 > /dev/null 2>&1; then exit 1; fi

# A full template must round-trip. Reject bad alignment and negative sizes.
size=$(printf 'DATA_VMADDR=E00000 DATA_END=2E00000\n' |
    "$bin/macho-layout" "$template" header.hex2)
test "$size" = 41943040
cmp "$template" header.hex2
for meta in '610001 DATA_END=610002' '610000 DATA_END=600000' 'X DATA_END=1'; do
    if printf 'DATA_VMADDR=%s\n' "$meta" |
        "$bin/macho-layout" "$template" bad.hex2 2> /dev/null; then exit 1; fi
done

# Padding may fill the last segment. It must never truncate the image.
"$bin/macho-layout" --pad header.hex2 65536
test "$(wc -c < header.hex2)" -eq 65536
printf x >> header.hex2
if "$bin/macho-layout" --pad header.hex2 65536 2> /dev/null; then exit 1; fi
test "$(wc -c < header.hex2)" -eq 65537
