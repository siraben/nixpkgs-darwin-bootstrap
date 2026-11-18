# Reconstructed proposal-final

## Base and preserved work

The remote has no `master` branch. `proposal-final` is based on `origin/main`
at `0d32bd4dd5df3210845f13030d23b62b54f059a7`, the upstream default at fetch time.
The previous detached proposal is `f86aedce0ec34c8b3a5152d00f979eac6990039c`.
The old review worktree's staged tree exactly matches proposal commit `a25ca8d`.
Neither old worktree was changed or removed.

This reconstruction retains all upstream shell fixes: fail-closed complete core
libgcc builds, shared GCC settings, runtime helper link-map tests, reliable
TinyCC wrapper staging, sparse catm padding, corrected Mach-O extents, opt-in
signing, RSS metrics, and the published October signed/unsigned measurements.
Historical results are not fresh validation of this reconstructed branch.

## Integrated proposal fixes

- Native Git hex1/hex2 source blobs, rather than LFS pointers that Nix's Git
  fetcher cannot materialize.
- Coreutils patch dependency context, installed executable modes and smoke test.
- GCC 4.6 backend reuse disabled by default; retained generator/generated-source
  boundaries remain disclosed. Finalized C++ artifacts are retained for audit.
- Modern GCC build-preprocessor propagation and backtrace-stub sysroot fix.
- Bootstrap/strict Hello equality plus separate policy-specific reference hash.
- Nix-side signed private tool copies and corrected ELF converter LINKEDIT
  layout. The old proposal's uncommitted sibling `ranlib` fix is included.
- Provenance/audit and controlled benchmark tools. Review timings coexist with
  the upstream metrics and measure its signing wrapper, not a bypass path.
- Shell timing campaigns clear partial-build/toolchain overrides, include signing
  helpers in their input manifest, and reject low disk space before resetting
  their dedicated target. Traversal in the target path is rejected.

## Source archive repair

`~/Downloads/darwin-bootstrap 2.tar.gz` had no source changes compared with
`darwin-bootstrap.tar.gz`: it only added 96 local Pi task files (70,007 bytes).
Both omitted all 63 tracked symlinks, including step 01's source input, while
including local test executables, objects and header-cache stamps.

`scripts/package-source.py` instead exports a named commit with Git, validates
all tracked entries, preserves relative symlinks and executable modes, rejects
LFS pointers and missing/escaping symlink targets, and publishes a deterministic
archive under one versioned directory. Its JSON sidecar records revision,
SHA-256, file count and symlink count. It never overwrites an existing release.
It is a source release, not an offline bundle: upstream tarballs must be fetched
and hash-verified after extraction. The old Downloads files are left untouched.

## Verification and limits

Verification is recorded below as checks complete. Full GCC rebuilds require
additional free disk space: the APFS container had approximately 8.6 GiB free at
integration start, below even the review harness's 10 GiB preflight minimum.
The signed/unsigned shell harness uses a stricter 25 GiB minimum. No unrelated
build output, Nix-store path, user archive or old worktree is deleted to make
room automatically.

The project still has the host semantic-transformation and runtime-stub trust
boundaries catalogued in [BOOTSTRAP-REVIEW.md](BOOTSTRAP-REVIEW.md). Integrating
this proposal does not remove those boundaries or establish a faithful
"4 KiB plus text" bootstrap. Full C/C++ correctness and five-sample performance
claims require the documented rebuilds and evidence review; unit tests alone
cannot establish them.
