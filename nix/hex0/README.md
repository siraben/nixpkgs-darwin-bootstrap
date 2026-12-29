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
self-assembled executable without a Nixpkgs package set. Its recursive
hash also checks the executable bit.

## Reconstruct the arm64 seed

On Apple silicon, run `nix/scripts/stage0/regen-hex0-aarch64-seed.sh --check`.
This independent check assembles the instructions with Clang, places them
after the [native Mach-O header](../stage0/aarch64/header.hex0), and hashes
the complete 16 KiB page. The original signer reserved 18,272 bytes for a
260-byte signature. Preserve the full reservation because its size appears
in the signed load commands. The host verifies the result with `codesign`.

The check compares the binary, SHA-256 and annotated listing, then runs
the reconstructed assembler on that listing. Only `--write` replaces the
three files. If the seed changes, review the listing and update its
recursive hash in [hex0-raw.nix](../stage0-posix/hex0-raw.nix).
