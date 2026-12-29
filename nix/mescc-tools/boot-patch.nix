context:
import ./m2-tool.nix context {
  pname = "boot-patch";
  src = ../../sources/tools/boot-patch.c;
  description = "Apply the unified diffs needed before GNU Patch is available";
  checkPhase = ''
    runHook preCheck
    sh ${../../scripts/check-boot-patch.sh} ./boot-patch
    runHook postCheck
  '';
}
