# Darwin hex0 seeds

Each architecture has a separate starting executable in `seed/` at the
repository root. The x86_64 seed is 4,096 bytes. The arm64 seed is 34,656
bytes including its ad hoc signature. Neither build needs the other seed.

`hex0 INPUT OUTPUT` decodes pairs of hexadecimal digits. It ignores
whitespace and comments starting with `#` or `;`. Each `.hex0` listing
records the bytes of the corresponding executable. Check the executable's
SHA-256 before running it, then assemble its listing and compare every byte.
This checks consistency. Reviewing the bytes is still necessary to establish
what the starting program does.

The `.S` and C files help with that review. The bootstrap never compiles
them to obtain the seed. Import `nix/stage0-posix/hex0-raw.nix` to build the
self-assembled executable without a Nixpkgs package set. The `hex0` package
adds a conventional directory layout and more tests using an existing stdenv.
