# GCC 10 can read the SDK headers. Build the archive tools here so the
# next compiler and its libraries can use them throughout their builds.
{
  boot-patch,
  bootstrap-gnumake,
  cctools,
  darwinBuildTools,
  gcc10,
  runCommand,
  ...
}:
runCommand "cctools-ar" { src = cctools.src; } ''
  ${darwinBuildTools.setup}
  export CC=${gcc10}/bin/gcc MACOSX_DEPLOYMENT_TARGET=10.15

  # GCC 10 predates fixed underlying enum types. These anonymous enums
  # only name constants. The function arguments keep their exact widths.
  mkdir -p include/stuff
  cp "$src/include/stuff/depinfo.h" include/stuff/
  chmod u+w include/stuff/depinfo.h
  ${boot-patch}/bin/boot-patch -p1 <${../patches/cctools/depinfo.patch}

  ${bootstrap-gnumake}/bin/make -r -j"$NIX_BUILD_CORES" -f ${./Makefile}
  mkdir -p "$out/bin"
  install -m755 ar ranlib "$out/bin/"

  # Darwin ar runs its sibling ranlib by default. Verify the symbol
  # index by linking a client, including a member with a long name.
  printf 'int answer(void) { return 42; }\n' > answer.c
  printf 'int answer(void);\nint main(void) { return answer() != 42; }\n' > main.c
  "$CC" -c answer.c -o 'archive member with spaces.o'
  "$out/bin/ar" rc libanswer.a 'archive member with spaces.o'
  "$CC" main.c libanswer.a -o main
  ./main
''
