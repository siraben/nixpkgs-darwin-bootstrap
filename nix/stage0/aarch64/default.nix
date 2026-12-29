# Each assembler is the next derivation's builder. No shell, compiler,
# object file, linker or signing utility is in this graph.
{ raw }:
let
  system = "aarch64-darwin";
  image =
    {
      name,
      builder,
      listing,
      words,
      pageHash,
    }:
    let
      header = builtins.readFile ./header.hex0;
      body = builtins.readFile listing;
      padding = builtins.concatStringsSep "\n" (
        builtins.genList (_: "00000000") ((16384 - 712) / 4 - words)
      );
      signature = builtins.readFile ./signature.hex0;
      # Empty requirements, empty CMS slot and trailing alignment.
      end = ''
        fa de 0c 01 00 00 00 0c 00 00 00 00
        fa de 0b 01 00 00 00 08 00 00 00 00 00 00 00 00 00 00 00
      '';
      input = builtins.toFile (baseNameOf listing) (
        builtins.concatStringsSep "\n" [
          header
          body
          padding
          signature
          pageHash
          end
        ]
      );
    in
    assert builtins.match "[0-9a-f]{64}" pageHash != null;
    assert words > 0 && words <= 3918;
    derivation {
      inherit system builder;
      name = "darwin-stage0-${name}-aarch64";
      __impureHostDeps = [ "/usr/lib/libSystem.B.dylib" ];
      args = [
        input
        (placeholder "out")
      ];
    };
in
rec {
  hex1 = image {
    name = "hex1";
    builder = raw;
    listing = ./hex1.hex0;
    words = 137;
    pageHash = "818877101f51915f29bb43c5bf2b9755117471908f21619ae71d3cb58c8d5a77";
  };
  hex2 = image {
    name = "hex2";
    builder = hex1;
    listing = ./hex2.hex1;
    words = 245;
    pageHash = "4b796cd1c6f97e0c38c08baf734915edee85dd1e815e97f929db18929d575756";
  };
  m0 = image {
    name = "m0";
    builder = hex2;
    listing = ./m0.hex2;
    words = 591;
    pageHash = "0644ed2ffc13ddbca491cb3863be1c7b9bf74af6bc1b61a2c799c25420f3e7fb";
  };
}
