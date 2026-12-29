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

  # A Darwin arm64 code page is 16 KiB. Pad the body to __LINKEDIT
  # and attach the CodeDirectory with its expected page hashes. Darwin
  # verifies the executable pages against these hashes at run time.
  trailer = bytes: hashes:
    let
      count = builtins.length hashes;
      remaining = count * 16384 - 712 - bytes;
      zeros = n: builtins.concatStringsSep "" (builtins.genList (_: "00") n);
      padding = builtins.genList (_: zeros 32) (remaining / 32);
      prefix = if count == 1 then ./signature.hex0 else ./signature32.hex0;
    in
    assert count == 1 || count == 2;
    assert builtins.all (hash: builtins.match "[0-9a-f]{64}" hash != null) hashes;
    assert bytes > 0 && remaining >= 0;
    builtins.concatStringsSep "\n" (padding ++ [
      (zeros (remaining - (remaining / 32) * 32))
      (builtins.readFile prefix)
    ] ++ hashes ++ [
      # Empty requirements, empty CMS slot and trailing alignment.
      "fa de 0c 01 00 00 00 0c 00 00 00 00"
      "fa de 0b 01 00 00 00 08 00 00 00 00 00 00 00 00 00 00 00"
      ""
    ]);

  # Before catm exists, join the three literal inputs at evaluation.
  image = name: builder: listing: words: hash:
    compile name builder (builtins.toFile (baseNameOf listing) (
      builtins.concatStringsSep "\n" [
        (builtins.readFile ./header.hex0)
        (builtins.readFile listing)
        (trailer (words * 4) [ hash ])
      ]
    ));

  # Offset references are resolved after prepending the Mach-O header.
  link = name: body: bytes: hashes:
    let
      header = if builtins.length hashes == 1 then ./header.hex0 else ./header32.hex0;
      tail = builtins.toFile "${name}-tail.hex0" (trailer bytes hashes);
      listing = join "${name}-image" [ header body tail ];
    in
    compile name tools.hex2 listing;

  tools = rec {
    hex1 = image "hex1" raw ./hex1.hex0 137
      "818877101f51915f29bb43c5bf2b9755117471908f21619ae71d3cb58c8d5a77";
    hex2 = image "hex2" hex1 ./hex2.hex1 245
      "4b796cd1c6f97e0c38c08baf734915edee85dd1e815e97f929db18929d575756";
    m0 = image "m0" hex2 ./m0.hex2 591
      "0644ed2ffc13ddbca491cb3863be1c7b9bf74af6bc1b61a2c799c25420f3e7fb";
    catm = image "catm" hex2 ./catm.hex2 61
      "714cb1432a978a20ccec7b31929ebb191fe56d38c8c44534eeacb89139f27080";

    cc = link "cc" (compile "cc-body" m0 ./cc.M1) 25521 [
      "73b9d49dae4a6c44878d6243f332c29fa65adc2a8776e2e6783da5f5c8f8a318"
      "9f378ecfb027d82e08b937c7238d1c6f6cfd3bd59e5001c143d82b1e180276a3"
    ];

    return42 =
      let
        generated = compile "return42-m1" cc ./return42.c;
        source = join "return42-source" [ ./runtime.M1 generated ];
        body = compile "return42-body" m0 source;
      in
      link "return42" body 640 [
        "df034cbcf9b2847087192c6d6c9ede5697f9bc15f06a7c04ac924bfaca2a3c93"
      ];
  };
in
tools
