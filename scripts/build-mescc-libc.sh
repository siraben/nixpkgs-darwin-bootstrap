#!/bin/sh
# Shared shell/Nix build for Mes libc and the larger variant used by TinyCC.
# The caller supplies the source tree, interpreter and tools. Each invocation
# starts in a new directory so a failed build cannot donate stale objects.
set -eu
variant=$1
cp "$2" config.sh
dest=$3
mkdir -p m1 logs "$dest"
. ./config.sh
. "$MES_PREFIX/build-aux/configure-lib.sh"

case "$variant" in
  libc)     inputs=$libc_SOURCES;     archive=libc.M1;     symbols='write _open3' ;;
  libc-tcc) inputs=$libc_tcc_SOURCES; archive=libc+tcc.M1; symbols='fprintf setjmp' ;;
  *) exit 2 ;;
esac

export srcdest="$MES_PREFIX/" includedir="$MES_PREFIX/include" libdir="$MES_PREFIX/lib"
export MES_STACK=6000000 MES_ARENA=60000000 MES_MAX_ARENA=60000000
for source in $inputs; do
  mapped=$source
  case "$source" in
    lib/linux/*) mapped=lib/darwin/${source#lib/linux/} ;;
  esac
  if [ ! -f "$MES_PREFIX/$mapped" ]; then mapped=$source; fi
  printf '%s -> %s\n' "$source" "$mapped" >> logs/sources.map
  object="m1/$(printf %s "${mapped%.c}" | tr / -).M1"
  "$MES" --no-auto-compile -e main "$MESCC" -- \
    -S -I "$includedir" -D HAVE_CONFIG_H=1 "$MES_PREFIX/$mapped" -o "$object" \
    > "$object.stdout" 2> "$object.stderr"
  # MesCC incorporates the output name into string labels. Clean in a
  # separate file so the raw compiler output uses the canonical name.
  "$M1_SPLIT" --clean-mescc < "$object" > "$object.clean"
  mv "$object.clean" "$object"
  test -s "$object"
  chmod 444 "$object"
  printf '%s\n' "$object" >> logs/objects.list
done

# Preserve source order in each section. The globals unit is all data.
# The exit table starts at a real symbol, which must survive the split.
emit_section() {
  while IFS= read -r object; do
    case "${object##*/}" in
      lib-mes-globals.M1) if [ "$1" = --data ]; then cat "$object"; fi ;;
      lib-stdlib-exit.M1) "$M1_SPLIT" "$1" --split-label :__call_at_exit < "$object" ;;
      *) "$M1_SPLIT" "$1" --split-label :ELF_data < "$object" ;;
    esac
  done < logs/objects.list
}

{
  emit_section --code
  printf ':ELF_data\n:HEX2_data\n'
  emit_section --data
} > "$archive"
for symbol in $symbols __sys_call4 ELF_data; do
  grep -q "^:$symbol" "$archive"
done
cp "$archive" logs/sources.map logs/objects.list "$dest/"
