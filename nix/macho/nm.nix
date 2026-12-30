# GCC 10 derives the visibility of its hand-written assembly from nm -pg.
{ stage1, assembler }:
stage1.stdenv.mkDerivation {
  name = "darwin-seed-nm";
  allowedReferences = [ ];
  buildCommand = ''
    mkdir -p "$out/bin"
    cp ${./ld/macho.h} macho.h
    cp ${./ld/ld.h} ld.h
    cp ${./ld/input.c} input.c
    cp ${./nm.c} nm.c
    "$CC" nm.c input.c -o "$out/bin/nm"

    cat > symbols.s <<'EOF'
    .text
    .globl _entry
    _entry:
        jmp _target
    EOF
    ${assembler}/bin/as -arch x86_64 -o symbols.o symbols.s
    "$out/bin/nm" -pg symbols.o > actual
    printf '0000000000000000 T _entry\n                 U _target\n' > expected
    cmp expected actual
  '';
}
