#!/usr/bin/env bash
set -eo pipefail

cc1=${GCC46_PHASE36_CC1:?}
as_filter=${GCC46_PHASE36_AS:?}
# Reading from stdin keeps the temporary directory out of TinyCC's
# ELF file symbols. pipefail propagates errors from all three tools.
assemble() {
  case "$input" in
    *.s) "$as_filter" < "$input" ;;
    *) "$cc1" "${common_args[@]}" "$input" -o - | "$as_filter" ;;
  esac | "${GCC46_PHASE36_TCC:?}" -x assembler -c - -o "$1"
}
version=${GCC46_PHASE36_VERSION:?}

mode="link"
out=
input=
compiler_args=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -print-multi-directory|-print-multi-os-directory)
      echo .
      exit 0
      ;;
    --version|-dumpversion)
      echo "xgcc (GCC) $version"
      exit 0
      ;;
    -v)
      compiler_args+=("-version")
      shift
      ;;
    -E)
      mode=preprocess
      shift
      ;;
    -S)
      mode=assembly
      shift
      ;;
    -c)
      mode=object
      shift
      ;;
    -o)
      out=$2
      shift 2
      ;;
    -o*)
      out=${1#-o}
      shift
      ;;
    -B|-isystem|-iquote|-idirafter|-include|-imacros|-MF|-MT|-MQ)
      case "$1" in
        -B) ;;
        *) compiler_args+=("$1" "$2") ;;
      esac
      shift 2
      ;;
    -B*|-pipe|-dynamic|-static|--sysroot=*)
      shift
      ;;
    -I*|-D*|-U*|-O*|-g*|-f*|-m*|-W*|-std=*|-ansi|-pedantic|-nostdinc)
      compiler_args+=("$1")
      shift
      ;;
    -M|-MM|-MD|-MMD|-MP)
      compiler_args+=("$1")
      shift
      ;;
    *.c|*.i|*.s|*.S)
      input=$1
      shift
      ;;
    *)
      shift
      ;;
  esac
done

if [ -z "$input" ]; then
  echo "xgcc-bootstrap: no input files" >&2
  exit 1
fi

case "$input" in
  /*) ;;
  *) input="$PWD/$input" ;;
esac

# The caller supplies the prepared headers with -isystem. Do not consult
# ambient Darwin include/framework paths, even for configure's empty probes.
common_args=(
  -quiet
  -nostdinc
  -D__DYNAMIC__
  -fPIC
  -mmacosx-version-min=10.6
  -mtune=core2
  "${compiler_args[@]}"
)

case "$mode" in
  preprocess)
    if [ -n "$out" ]; then
      exec "$cc1" -E "${common_args[@]}" "$input" -o "$out"
    fi
    exec "$cc1" -E "${common_args[@]}" "$input"
    ;;
  assembly)
    [ -n "$out" ] || out="${input%.*}.s"
    exec "$cc1" "${common_args[@]}" "$input" -o "$out"
    ;;
  object|link)
    if [ -z "$out" ]; then
      if [ "$mode" = link ]; then
        out=a.out
      else
        out="${input%.*}.o"
      fi
    fi
    if [ "$mode" = link ]; then
      tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/gcc46-xgcc.XXXXXX")"
      trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM
      assemble "$tmpdir/input.o"
      "$GCC46_PHASE36_TCC" "$tmpdir/input.o" -o "$out"
    else
      assemble "$out"
    fi
    ;;
esac
