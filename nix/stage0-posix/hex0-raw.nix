# This builder must be usable before nixpkgs has a shell or a stdenv.
# Check the input *before* execution. The separate NAR hash pins the
# self-assembled output, including its executable bit.
{ system }:
let
  seed = {
    x86_64-darwin = {
      arch = "amd64";
      narHash = "sha256-mhpjdYIVBewf7qpZf3cyrJm6wmv2TRNYJ+e7oQ0eIZ0=";
    };
    aarch64-darwin = {
      arch = "aarch64";
      narHash = "sha256-4aelXMpdU64C1SDqat3FdqJd27h8e1vI3xpHsYNxx44=";
    };
  }.${system} or (throw "Unsupported Darwin seed system: ${system}");
  name = "hex0-${seed.arch}-darwin";
  builder = ../../seed + "/${name}";
  pin = builtins.readFile (../../seed + "/${name}.sha256");
in
if builtins.hashFile "sha256" builder + "\n" != pin then
  throw "SHA-256 mismatch for ${name}"
else
  derivation {
    inherit system builder;
    name = "hex0-raw";
    # dyld loads libSystem even though the assembler uses direct syscalls.
    __impureHostDeps = [ "/usr/lib/libSystem.B.dylib" ];
    args = [
      (../hex0 + "/${name}.hex0")
      (placeholder "out")
    ];
    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = seed.narHash;
  }
