{ root, ... }@context:
import ./m2-tool.nix context {
  pname = "m1-split";
  src = ../bootstrap/m1-split.c;
  checkPhase = ''
    runHook preCheck
    ./m1-split --code < ${root + "/mescc-tools/fixtures/m1-split-smoke.M1"} > smoke.code
    cmp smoke.code ${root + "/mescc-tools/fixtures/m1-split-smoke.code.expected"}
    ./m1-split --data < ${root + "/mescc-tools/fixtures/m1-split-smoke.M1"} > smoke.data
    cmp smoke.data ${root + "/mescc-tools/fixtures/m1-split-smoke.data.expected"}
    ./m1-split --data < ${root + "/mescc-tools/fixtures/m1-split-smoke-noeol.M1"} > smoke.noeol
    cmp smoke.noeol ${root + "/mescc-tools/fixtures/m1-split-smoke-noeol.data.expected"}
    sh ${../../scripts/check-m1-split.sh} "$PWD/m1-split"
    runHook postCheck
  '';

  description = "M1 code/data splitter for the tcc link path (M2-Planet C build)";
}
