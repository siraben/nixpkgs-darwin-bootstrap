context:
import ./m2-tool.nix context {
  pname = "elf64-to-m1";
  src = ../bootstrap/elf64-to-m1.c;
  description = "Convert TinyCC ELF64 objects and relocations to M1";
  checkPhase = ''
    runHook preCheck
    # A Mach-O executable is not a relocatable object. The TinyCC link
    # probes exercise the successful path using actual TinyCC output.
    if ./elf64-to-m1 --symbols ./elf64-to-m1 2>format.err; then
      echo "accepted a Mach-O executable as ELF" >&2
      exit 1
    fi
    grep -Fq 'expected ELF magic' format.err
    runHook postCheck
  '';
}
