# This builder must be usable before nixpkgs has a shell or a stdenv.
# Check the input *before* execution. The separate NAR hash pins the
# self-assembled output, including its executable bit.
{
  system,
  seedSystem ? system,
  seedTag ? "",
}:
let
  systems = {
    x86_64-darwin = {
      arch = "amd64";
      narHash = "sha256-mhpjdYIVBewf7qpZf3cyrJm6wmv2TRNYJ+e7oQ0eIZ0=";
    };
    aarch64-darwin = {
      arch = "aarch64";
      narHash = "sha256-4aelXMpdU64C1SDqat3FdqJd27h8e1vI3xpHsYNxx44=";
    };
  };
  select = platform: systems.${platform} or (throw "Unsupported Darwin system: ${platform}");
  seed = select seedSystem;
  target = select system;
  name = "hex0-${seed.arch}-darwin";
  rawName = if seedSystem == system then "hex0-raw" else "hex0-raw-${seed.arch}-to-${target.arch}";
  builder = ../../seed + "/${name}";
  pin = builtins.readFile (../../seed + "/${name}.sha256");
in
if builtins.hashFile "sha256" builder + "\n" != pin then
  throw "SHA-256 mismatch for ${name}"
else
  derivation {
    inherit builder;
    system = seedSystem;
    # Give the cross-assembled output its own fixed-output path. A cached
    # native build must not satisfy a request to test the other seed.
    # A timing run can also request a new path for the same verified bytes.
    name = if seedTag == "" then rawName else "${rawName}-${seedTag}";
    # dyld loads libSystem even though the assembler uses direct syscalls.
    __impureHostDeps = [ "/usr/lib/libSystem.B.dylib" ];
    args = [
      (../hex0 + "/hex0-${target.arch}-darwin.hex0")
      (placeholder "out")
    ];
    outputHashMode = "recursive";
    outputHashAlgo = "sha256";
    outputHash = target.narHash;
  }
