# shellcheck shell=bash
# The first signer reserves its own space. Nixpkgs' sigtool delegates
# that step to codesign_allocate before writing a new CodeDirectory.
set -eu -o pipefail
: "${src:?}" "${version:?}" "${CC:?}" "${llvm:?}" "${out:?}"
root=cctools-cctools-$version
gzip -dc "$src" | tar xf - "$root/misc/codesign_allocate.c" "$root/include" "$root/libstuff"
cd "$root"
mkdir -p "$out/bin"
tool=$out/bin/codesign_allocate

# Use the same cctools release as the assembler. The allocator needs
# only the Mach-O reader and writer from libstuff. It never signs.
"$CC" -O1 -g0 -Wl,-dead_strip -isystem include -isystem include/stuff \
    -DCURRENT_PROJECT_VERSION="\"cctools-$version\"" \
    misc/codesign_allocate.c \
    libstuff/{align,allocate,apple_version,arch,arch_usage,breakout,bytesex}.c \
    libstuff/{checkout,crc32,diagnostics,errors,fatal_arch,fatals}.c \
    libstuff/{get_arch_from_host,get_toc_byte_sex,ofile,ofile_error,print}.c \
    libstuff/{rnd,set_arch_flag_name,swap_headers,write64,writeout}.c \
    -o "$tool"

# Reproduce sigtool's -A request using this executable as the input.
# Inspect the reserved bytes without running the unfinished copy.
"$llvm/bin/llvm-otool" -h "$tool" > header
read -r _ cpu subtype _ <<< "$(tail -n 1 header)"
"$tool" -i "$tool" -A "$cpu" "$subtype" 4096 -o reserved
"$llvm/bin/llvm-otool" -l reserved | awk '
    $1 == "cmd" { signature = $2 == "LC_CODE_SIGNATURE" }
    signature && $1 == "datasize" && $2 == 4096 { found = 1 }
    END { exit !found }
'
