{ root, ... }@context:
import ./m2-tool.nix context {
  pname = "synth-inject";
  src = ../bootstrap/synth-inject.c;
  checkPhase = ''
    runHook preCheck
    ./synth-inject ${root + "/mescc-tools/fixtures/synth-inject-smoke.M1"} > smoke.out
    cmp smoke.out ${root + "/mescc-tools/fixtures/synth-inject-smoke.expected"}
    ## no-op path: a stream with no undefined synth refs passes through
    ./synth-inject ${root + "/mescc-tools/fixtures/synth-inject-noop.M1"} > noop.out
    cmp noop.out ${root + "/mescc-tools/fixtures/synth-inject-noop.expected"}
    runHook postCheck
  '';

  description = "Cross-object synth-label injector for the tcc link path (M2-Planet C build)";
}
