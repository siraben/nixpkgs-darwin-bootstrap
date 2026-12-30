# shellcheck shell=bash
# shellcheck disable=SC2154 # Nix provides out and the tool paths.
# Use the release's matching getopt headers. Enable all of its filters,
# match finders and checks in both the library and the command.
cp lib/getopt.in.h lib/getopt.h
printf '#define HAVE_%s 1\n' \
    CHECK_{CRC32,CRC64,SHA256} MF_{BT2,BT3,BT4,HC3,HC4} \
    LZIP_DECODER DECODERS ENCODERS \
    {DECODER,ENCODER}_{LZMA1,LZMA2,DELTA,X86,ARM,ARMTHUMB,ARM64,IA64,POWERPC,RISCV,SPARC} \
    >> config.h

mkdir -p objects "$out/bin" "$out/lib" "$out/include/lzma"
flags=(-I. -Ilib -Isrc/common -Isrc/liblzma/api -DHAVE_CONFIG_H)
for file in src/common/tuklib_physmem.c \
    src/liblzma/{common,delta,lz,lzma,simple}/*.c \
    src/liblzma/check/{check,crc32_fast,crc64_fast,sha256}.c \
    src/liblzma/rangecoder/price_table.c; do
    # Skip threaded code and the generator for the table in the release.
    case "$file" in
        *_mt.c | */hardware_cputhreads.c | */outqueue.c | *_tablegen.c) continue ;;
    esac
    object=${file##*/}
    "$CC" "${flags[@]}" -Isrc/liblzma/{common,check,lz,rangecoder,lzma,delta,simple} \
        -DTUKLIB_SYMBOL_PREFIX=lzma_ -c "$file" -o "objects/${object%.c}.o"
done
"$AR" rc "$out/lib/liblzma.a" objects/*.o
"$RANLIB" "$out/lib/liblzma.a"
cp src/liblzma/api/lzma.h "$out/include/"
cp src/liblzma/api/lzma/*.h "$out/include/lzma/"

"$CC" "${flags[@]}" src/xz/*.c lib/getopt{,1}.c poll.c dirname.c \
    src/common/tuklib_{exit,open_stdxxx,progname}.c \
    src/common/tuklib_mbstr_{fw,nonprint,width,wrap}.c \
    "$out/lib/liblzma.a" -o "$out/bin/xz"
for name in unxz xzcat lzma unlzma lzcat; do
    ln -s xz "$out/bin/$name"
done

# Match the switch and environment used by Nixpkgs' default unpack hook.
"$out/bin/xz" -c --check=sha256 COPYING |
    XZ_OPT=--threads=2 "$out/bin/xz" -d > result
cmp COPYING result
