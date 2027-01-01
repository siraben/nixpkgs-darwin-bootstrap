# Both Intel linkers sign configure probes by default. The final linker
# must also give a stripped program the same UUID in every build directory.
{
  lib,
  intel,
  final,
}:
old: {
  patches =
    old.patches
    ++ lib.optional intel ./ld64-sign-intel.patch
    ++ lib.optional final ./ld64-debug-map.patch;
  postFixup =
    (old.postFixup or "")
    + lib.optionalString intel ''
      otool -l "$out/bin/ld" > commands
      grep -q LC_CODE_SIGNATURE commands
      echo 'int main(void) { return 0; }' > probe.c
      "$CC" --ld-path="$out/bin/ld" -L"$SDKROOT/usr/lib" probe.c -o probe
      otool -l probe > commands
      grep -q LC_CODE_SIGNATURE commands
    ''
    + lib.optionalString final ''
      # ld64 records the path of main.o for dsymutil. Vary its length
      # enough to move the signature even after alignment.
      for dir in short a-longer-build-directory; do
        mkdir "$dir"
        (
          cd "$dir"
          echo 'int main(void) { return 0; }' > main.c
          "$CC" -g -c main.c
          "$CC" --ld-path="$out/bin/ld" -L"$SDKROOT/usr/lib" main.o -o main
          otool -l main > commands
          grep -q LC_UUID commands
          grep -q LC_CODE_SIGNATURE commands
          "$STRIP" -S main
        )
      done
      cmp short/main a-longer-build-directory/main
    '';
}
