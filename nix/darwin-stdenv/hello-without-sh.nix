# Keep the same builder and inputs as the final Nixpkgs package. Change
# the finished derivation because mkDerivation adds /bin/sh on Darwin.
{ hello, ... }:
let
  restricted = hello.overrideDerivation (old: {
    __impureHostDeps = builtins.filter (path: path != "/bin/sh") old.__impureHostDeps;
    preUnpack = ''
      # Nix can also grant access through its global sandbox paths.
      for file in /bin/sh /bin/bash /usr/bin/true; do
        if { : < "$file"; } 2>/dev/null; then
          echo "The sandbox allowed a read of $file" >&2
          exit 1
        fi
      done
      echo "Host shells blocked"
    ''
    + (old.preUnpack or "");
  });
in
{
  original = hello.outPath;
  check = restricted.drvPath;
}
