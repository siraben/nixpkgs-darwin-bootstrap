# Each builder comes from a previous stage. LC_MAIN accepts ordinary
# paths, so these derivations need no shell, linker or signing utility.
{ raw }:
let
  run =
    name: builder: args:
    derivation {
      system = "aarch64-darwin";
      name = "darwin-stage0-${name}-aarch64";
      __impureHostDeps = [ "/usr/lib/libSystem.B.dylib" ];
      inherit builder args;
    };
  out = placeholder "out";
  compile =
    name: builder: input:
    run name builder [
      input
      out
    ];
  join = name: files: run name tools.catm ([ out ] ++ files);

  # Before the Mach-O writer exists, pad a single page to __LINKEDIT.
  # The expected SHA-256 covers the header, code and all padding. The
  # kernel verifies that page when launching the builder.
  trailer =
    words: hash:
    let
      remaining = 16384 - 712 - words * 4;
      zeros = n: builtins.concatStringsSep "" (builtins.genList (_: "00") n);
      padding = builtins.genList (_: zeros 32) (remaining / 32);
    in
    assert words > 0 && remaining >= 0;
    assert builtins.match "[0-9a-f]{64}" hash != null;
    builtins.concatStringsSep "\n" (
      padding
      ++ [
        (zeros (remaining - (remaining / 32) * 32))
        (builtins.readFile ./signature.hex0)
        hash
        # Empty requirements, empty CMS slot and trailing alignment.
        "fa de 0c 01 00 00 00 0c 00 00 00 00"
        "fa de 0b 01 00 00 00 08 00 00 00 00 00 00 00 00 00 00 00"
        ""
      ]
    );

  # Join literal listings at evaluation. No generated machine code here.
  image =
    name: builder: listing: words: hash:
    compile name builder (
      builtins.toFile (baseNameOf listing) (
        builtins.concatStringsSep "\n" [
          (builtins.readFile ./header.hex0)
          (builtins.readFile listing)
          (trailer words hash)
        ]
      )
    );

  # hex2 resolves offsets relative to the header. The native writer
  # sizes the segments and computes all page hashes from the result.
  link =
    name: body:
    let
      listing = join "${name}-image" [
        ./header.hex0
        body
      ];
      unsigned = compile "${name}-unsigned" tools.hex2 listing;
    in
    compile name tools.macho unsigned;

  libc = ../../M2libc/aarch64;
  sources = ../../../sources/stage0-posix;
  bootstrap = ../../M2libc/Darwin/bootstrap.c;
  runtime = [
    ./runtime.M1
    (libc + "/libc-core-Darwin.M1")
  ];
  assemble =
    name: files:
    let
      source = join "${name}-source" files;
    in
    link name (compile "${name}-body" tools.m0 source);
  fromC =
    name: files:
    let
      source = join "${name}-c" ([ bootstrap ] ++ files);
      generated = compile "${name}-m1" tools.cc source;
    in
    assemble name (runtime ++ [ generated ]);

  # A single ordered source keeps both generations independent of the
  # checkout path. Neither compiler needs a preprocessor or host libc.
  m2Sources = [
    (sources + "/M2-Planet/cc.h")
    (sources + "/M2libc/bootstrappable.c")
  ]
  ++ map (file: sources + "/M2-Planet/${file}.c") [
    "cc_globals"
    "cc_reader"
    "cc_strings"
    "cc_types"
    "cc_emit"
    "cc_core"
    "cc_macro"
    "cc"
  ];
  m2Source = join "m2-c" ([ bootstrap ] ++ m2Sources);
  fromM2 =
    name: compiler: source:
    let
      generated = run "${name}-m1" compiler [
        "-A"
        "aarch64-darwin"
        "--bootstrap-mode"
        "-f"
        source
        "-o"
        out
      ];
    in
    assemble name (
      runtime
      ++ [
        (sources + "/M2libc/aarch64/aarch64_defs.M1")
        (libc + "/aarch64_defs.M1")
        generated
      ]
    );
  program =
    name: source:
    fromM2 name tools.m2 (
      join "${name}-c" [
        bootstrap
        source
      ]
    );

  tools = rec {
    hex1 =
      image "hex1" raw ./hex1.hex0 137
        "818877101f51915f29bb43c5bf2b9755117471908f21619ae71d3cb58c8d5a77";
    hex2 =
      image "hex2" hex1 ./hex2.hex1 245
        "4b796cd1c6f97e0c38c08baf734915edee85dd1e815e97f929db18929d575756";
    m0 =
      image "m0" hex2 ./m0.hex2 591
        "0644ed2ffc13ddbca491cb3863be1c7b9bf74af6bc1b61a2c799c25420f3e7fb";
    catm =
      image "catm" hex2 ./catm.hex2 61
        "714cb1432a978a20ccec7b31929ebb191fe56d38c8c44534eeacb89139f27080";

    macho =
      image "macho" hex2 ./macho.hex2 258
        "e9edb9c7dde9f6d9a3ee71494905a43e8722d426e119d7429ed89a38cb8dfff6";
    cc = link "cc" (compile "cc-body" m0 ./cc.M1);
    return42 = assemble "return42" [
      ./runtime.M1
      (compile "return42-m1" cc ./return42.c)
    ];

    compare = fromC "compare" [ ./compare.c ];
    m2-0 = assemble "m2-0" (runtime ++ [ (compile "m2-0-m1" cc m2Source) ]);
    m2-1 = fromM2 "m2-1" m2-0 m2Source;
    m2-2 = fromM2 "m2-2" m2-1 m2Source;
    m2 = run "m2" compare [
      m2-1
      m2-2
      out
    ];

    install = program "install" ./install.c;
    expand = program "expand" ../expand-response-params.c;
    expand-response-params =
      (run "expand-response-params" install [
        expand
        "expand-response-params"
        out
      ])
      // {
        meta.mainProgram = "expand-response-params";
      };
  };
in
tools
