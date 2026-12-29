context:
import ./m2-tool.nix context {
  pname = "boot-patch";
  src = ../../sources/tools/boot-patch.c;
  description = "Apply the unified diffs needed before GNU Patch is available";
  checkPhase = ''
    runHook preCheck
    mkdir source
    printf 'first\nold\nlast\n' > source/file
    printf 'first\nnew\nlast\n' > expected
    printf '%s\n' '--- a/file' '+++ b/file' '@@ -1,3 +1,3 @@' ' first' '-old' '+new' ' last' > edit
    for attempt in 1 2; do
      ./boot-patch -p1 -d source < edit
      cmp source/file expected
    done
    runHook postCheck
  '';
}
