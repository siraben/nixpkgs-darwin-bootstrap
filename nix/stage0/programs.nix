# Each stage keeps its predecessors in bin. Pass just the programs
# needed by later builds, so adding Make to PATH never selects TinyCC.
stage:
let
  select =
    name: source: programs:
    derivation {
      inherit name;
      inherit (source) system;
      builder = "/bin/sh";
      args = [
        "-ec"
        ''
          /bin/mkdir -p "$out/bin"
          for program do
            /bin/cp "${source}/bin/$program" "$out/bin/$program"
          done
        ''
        name
      ]
      ++ programs;
      __impureHostDeps = [
        "/bin/mkdir"
        "/bin/cp"
      ];
    };
in
{
  bootstrap-gnumake = select "bootstrap-gnumake" stage.make [ "make" ];
  bootstrap-text-tools = select "bootstrap-text-tools" stage.text-tools [
    "awk"
    "gawk"
    "sed"
    "grep"
    "egrep"
    "fgrep"
    "yacc"
  ];
}
