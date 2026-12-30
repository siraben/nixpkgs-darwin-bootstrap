# shellcheck shell=bash
: "${out:?}" "${compat:?}" "${version:?}"

# Apple uses #import to read a header just once. TinyCC understands
# #pragma once and #include. Two of these headers have no include guard.
for header in as/{app,as,atof-ieee,expr,flonum,frags,md,read,struc-symbol,symbols}.h; do
    sed 's/^#import /#include /' "$header" > header.new
    mv header.new "$header"
done
for header in as/{bignum,relax}.h; do
    {
        echo '#pragma once'
        cat "$header"
    } > header.new
    mv header.new "$header"
done

# Match the as-x86_64 target in cctools.xcodeproj. Link just the needed
# libstuff modules. The bootstrap driver signs the result before use.
mkdir -p "$out/bin"
"$CC" -I"$compat" -Ias -Iinclude -Iinclude/gnu -include libc.h \
    -DI386 -Di486 -Di586 -Di686 -DARCH64 -DNeXT_MOD \
    -D__private_extern__=extern -DHAVE_LIMITS_H '-D__has_include(x)=0' \
    "-DCURRENT_PROJECT_VERSION=\"cctools-$version\"" \
    as/{app,as,atof-generic,atof-ieee,dwarf2dbg,expr,fixes}.c \
    as/{flonum-const,flonum-copy,flonum-mult,frags,hash,hex-value}.c \
    as/{input-file,input-scrub,layout,messages,obstack,read}.c \
    as/{sections,symbols,write_object,xmalloc,i386}.c \
    libstuff/{apple_version,arch,best_arch,rnd,write64}.c \
    -o "$out/bin/as"

# GCC emits an external branch and a paired subtraction in its unwind
# table. Verify that the assembler produces an x86_64 MH_OBJECT.
cat > probe.s << 'EOF'
.text
.globl _call
_call:
    movq %xmm0, %r12
    movq %r12, %xmm0
    xgetbv
    jmp _target
.section __TEXT,__eh_frame,coalesced,no_toc+strip_static_syms+live_support
EH_frame1:
    .quad _call-.
.subsections_via_symbols
EOF
"$out/bin/as" -arch x86_64 -force_cpusubtype_ALL -mmacosx-version-min=10.15 -o probe.o probe.s
test "$(od -An -tx1 -N16 probe.o | tr -d ' \n')" = cffaedfe070000010300000001000000
