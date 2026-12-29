# Each builder comes from a previous stage. LC_MAIN accepts ordinary
# paths, so these derivations need no shell, linker or signing utility.
{ raw }:
let
  run = name: builder: args: derivation {
    system = "aarch64-darwin";
    name = "darwin-stage0-${name}-aarch64";
    __impureHostDeps = [ "/usr/lib/libSystem.B.dylib" ];
    inherit builder args;
  };
  out = placeholder "out";
  compile = name: builder: input: run name builder [ input out ];
  join = name: files: run name tools.catm ([ out ] ++ files);

  # Before the Mach-O writer exists, pad a single page to __LINKEDIT.
  # The expected SHA-256 covers the header, code and all padding. The
  # kernel verifies that page when launching the builder.
  trailer = words: hash:
    let
      remaining = 16384 - 712 - words * 4;
      zeros = n: builtins.concatStringsSep "" (builtins.genList (_: "00") n);
      padding = builtins.genList (_: zeros 32) (remaining / 32);
    in
    assert words > 0 && remaining >= 0;
    assert builtins.match "[0-9a-f]{64}" hash != null;
    builtins.concatStringsSep "\n" (padding ++ [
      (zeros (remaining - (remaining / 32) * 32))
      (builtins.readFile ./signature.hex0)
      hash
      # Empty requirements, empty CMS slot and trailing alignment.
      "fa de 0c 01 00 00 00 0c 00 00 00 00"
      "fa de 0b 01 00 00 00 08 00 00 00 00 00 00 00 00 00 00 00"
      ""
    ]);

  # Join literal listings at evaluation. No generated machine code here.
  image = name: builder: listing: words: hash:
    compile name builder (builtins.toFile (baseNameOf listing) (
      builtins.concatStringsSep "\n" [
        (builtins.readFile ./header.hex0)
        (builtins.readFile listing)
        (trailer words hash)
      ]
    ));

  # hex2 resolves offsets relative to the header. The native writer
  # sizes the segments and computes all page hashes from the result.
  link = name: body:
    let
      listing = join "${name}-image" [ ./header.hex0 body ];
      unsigned = compile "${name}-unsigned" tools.hex2 listing;
    in
    compile name tools.macho unsigned;

  tools = rec {
    hex1 = image "hex1" raw ./hex1.hex0 137
      "818877101f51915f29bb43c5bf2b9755117471908f21619ae71d3cb58c8d5a77";
    hex2 = image "hex2" hex1 ./hex2.hex1 245
      "4b796cd1c6f97e0c38c08baf734915edee85dd1e815e97f929db18929d575756";
    m0 = image "m0" hex2 ./m0.hex2 591
      "0644ed2ffc13ddbca491cb3863be1c7b9bf74af6bc1b61a2c799c25420f3e7fb";
    catm = image "catm" hex2 ./catm.hex2 61
      "714cb1432a978a20ccec7b31929ebb191fe56d38c8c44534eeacb89139f27080";

    macho = image "macho" hex2 ./macho.hex2 258
      "e9edb9c7dde9f6d9a3ee71494905a43e8722d426e119d7429ed89a38cb8dfff6";
    cc = link "cc" (compile "cc-body" m0 ./cc.M1);
    return42 =
      let
        generated = compile "return42-m1" cc ./return42.c;
        source = join "return42-source" [ ./runtime.M1 generated ];
        body = compile "return42-body" m0 source;
      in
      link "return42" body;
  };
in
tools
