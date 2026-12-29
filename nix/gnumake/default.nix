# The standalone stage keeps all its predecessors in bin. Expose just
# Make so adding it to PATH cannot also select an earlier C compiler.
{ make }:
derivation {
  name = "bootstrap-gnumake";
  inherit (make) system;
  builder = "/bin/sh";
  args = [
    "-ec"
    ''
      /bin/mkdir -p "$out/bin"
      exec /bin/cp ${make}/bin/make "$out/bin/make"
    ''
  ];
  __impureHostDeps = [
    "/bin/mkdir"
    "/bin/cp"
  ];
}
