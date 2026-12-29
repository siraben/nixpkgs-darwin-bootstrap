#!/bin/bash
# Compile C++ with cc1plus. Assemble and link with the same TinyCC
# driver used by the bootstrap C compiler. Bash 3 needs empty arrays.
set -eo pipefail
target=$(cd -P "$(dirname "$0")/../.." && pwd)
bin="$target/gcc46-cxx/bin"
CC1PLUS="$bin/cc1plus"
ASFILTER="$bin/gcc46-cxx-as-filter"
TCC="$target/bin/tcc-darwin-cc"
SYSROOT="$target/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
LIBSTDCXX="$target/work/libstdcxx46"
LIBSUPCXX="$target/gcc46-darwin-bootstrap-src/libstdc++-v3/libsupc++"
export MACOSX_DEPLOYMENT_TARGET=10.6

mode=link
out=
# Search the bootstrap C headers last for libstdc++'s include_next.
# Limit cc1plus to TinyCC's supported instruction set. Use the plain
# stat symbols provided by the bootstrap libc.
cc1args=(-quiet -nostdinc -mno-sse3 -D__BOOT_PLAIN_STAT__
  -I"$LIBSTDCXX/include" -I"$LIBSTDCXX/include/x86_64-apple-darwin"
  -I"$LIBSUPCXX" -isystem "$SYSROOT")
objs=()
srcs=()
arlibs=()   # explicit .a paths to link (tcc-darwin-cc resolves archive members)
ldirs=()    # -L dirs forwarded to tcc-darwin-cc
llibs=()    # -l libs forwarded to tcc-darwin-cc (it resolves lib<name>.a in -L dirs)

case "${1:-}" in
  --version|-dump*|-print-*)
    exec "$target/gcc46-bootstrap/bin/gcc" "$@" ;;
  -v)
    # libstdc++ selects gthr-default.h from this answer. The ELF
    # runtime uses the single-threaded model selected in step 49.
    if [ "$#" -eq 1 ]; then
      echo "Thread model: single" >&2
      exec "$target/gcc46-bootstrap/bin/gcc" --version
    fi ;;
esac

while [ $# -gt 0 ]; do
  case "$1" in
    -E) cc1args+=(-E); mode=preprocess; shift ;;
    -c) mode=object; shift ;;
    -S) mode=asm; shift ;;
    -o) out="$2"; shift 2 ;;
    -o*) out="${1#-o}"; shift ;;
    -I|-isystem|-iquote|-idirafter|-include|-D|-U) cc1args+=("$1" "$2"); shift 2 ;;
    -W*) shift ;;   # drop warnings: gcc-10's libstdc++ passes -W flags (e.g. -Wabi=2) that gcc-4.6 cc1plus rejects; warnings never affect codegen
    # Forward dependency-generation flags to cc1plus: its integrated preprocessor
    # writes a real .d listing every #include (autotools' depmode probe greps the
    # depfile for a specific header, so a synthetic "obj: src" line won't do).
    -MF|-MT|-MQ) cc1args+=("$1" "$2"); shift 2 ;;
    -MD|-MMD|-MP|-MG|-M|-MM|-MF*) cc1args+=("$1"); shift ;;
    -I*|-D*|-U*|-O*|-g*|-f*|-std=*|-nostdinc*) cc1args+=("$1"); shift ;;
    *.a) arlibs+=("$1"); shift ;;   # static archive (e.g. build-libiberty) -> pass to tcc
    # Forward -L/-l to tcc-darwin-cc, which resolves lib<name>.a from -L dirs
    # (needed for gcc-10's cc1 link: it passes the math libs as -lmpc -lmpfr
    # -lgmp -lz, NOT full .a paths).  tcc-darwin-cc skips any lib it can't find.
    -L) ldirs+=("-L$2"); shift 2 ;;
    -L*) ldirs+=("$1"); shift ;;
    -l*) llibs+=("$1"); shift ;;
    *.cc|*.cpp|*.cxx|*.C|*.c++|*.c|*.i|*.ii) srcs+=("$1"); shift ;;  # g++ compiles .c as C++ (autotools probes use conftest.c)
    *.o) objs+=("$1"); shift ;;
    *) cc1args+=("$1"); shift ;;
  esac
done

tmp="$(mktemp -d "${TMPDIR:-/tmp}/gxx-bootstrap.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

i=0
for s in "${srcs[@]}"; do
  i=$((i + 1))
  ## -E: cc1plus integrated preprocess; emit preprocessed text (configure
  ## uses `g++ -E` for header/feature checks). cc1plus -E writes to stdout.
  if [ "$mode" = preprocess ]; then
    if [ -z "$out" ]; then
      "$CC1PLUS" "${cc1args[@]}" "$s"
    else
      "$CC1PLUS" "${cc1args[@]}" "$s" -o "$out"
    fi
    continue
  fi
  "$CC1PLUS" "${cc1args[@]}" "$s" -o "$tmp/c$i.s"
  if [ "$mode" = asm ]; then
    "$ASFILTER" < "$tmp/c$i.s" > "${out:-${s%.*}.s}"
    continue
  fi
  "$ASFILTER" < "$tmp/c$i.s" > "$tmp/c$i.f.s"
  if [ "$mode" = object ] && [ "${#srcs[@]}" -eq 1 ]; then
    "$TCC" -c "$tmp/c$i.f.s" -o "${out:-${s%.*}.o}"
    exit 0
  fi
  if [ "$mode" = link ]; then
    o="$tmp/c$i.o"
  else
    o="${s%.*}.o"
  fi
  "$TCC" -c "$tmp/c$i.f.s" -o "$o"
  objs+=("$o")
done

[ "$mode" = link ] || exit 0
# During the libstdc++ build the archives may not exist yet.
libs=()
[ -f "$LIBSTDCXX/libstdc++.a" ] && libs+=("$LIBSTDCXX/libstdc++.a")
[ -f "$LIBSTDCXX/libsupc++/.libs/libsupc++.a" ] && libs+=("$LIBSTDCXX/libsupc++/.libs/libsupc++.a")
# Resolve explicit archives before the C++ runtime.
"$TCC" "${objs[@]}" "${arlibs[@]}" "${libs[@]}" "${ldirs[@]}" "${llibs[@]}" -o "${out:-a.out}"
