# The first yacc built Gawk. Gawk can now generate Berkeley Yacc's
# parser skeleton, including the reentrant parser needed by Bash.
{ system, text-tools }:
let
  host = import ../stage0/host-tools.nix;
  archives = import ../archives.nix;
in
derivation {
  name = "darwin-stage0-byacc";
  inherit system;
  builder = "/bin/sh";
  args = [ ./build.sh ];
  __impureHostDeps = host.files ++ host.archives ++ host.driver;
  tools = text-tools;
  src = archives."byacc-20260126.tgz";
}
