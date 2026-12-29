# Expose the tools under the conventional package names. In particular,
# both GCC routes use the very same cc1 and cc1plus files. This part of
# the graph is independent of stdenv, the SDK and Nixpkgs' binary tools.
let
  system = "x86_64-darwin";
  stage = import ./. { inherit system; };
  subtree =
    name: directory:
    derivation {
      inherit name system directory;
      builder = "/bin/sh";
      args = [
        "-ec"
        ''
          test -d "$directory"
          exec /bin/ln -s "$directory" "$out"
        ''
      ];
      __impureHostDeps = [ "/bin/ln" ];
    };
in
{
  boot-patch = stage.tools;
  tinycc-darwin-cc = subtree "tinycc-darwin-cc" "${stage.cc}/tcc-darwin-cc-root";
  bootstrap-gnumake = stage.make;
  gcc46-all-gcc = subtree "gcc46-all-gcc" "${stage.gcc46-frontends}/gcc46-all-gcc";
  gcc46-libgcc = subtree "gcc46-libgcc" "${stage.gcc46}/gcc46-libgcc";
  gcc46 = subtree "gcc46" "${stage.gcc46}/gcc46-bootstrap";
}
