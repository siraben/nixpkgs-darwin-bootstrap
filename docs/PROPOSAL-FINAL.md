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

Verified source revision: `46a223376502ef7cf779dc31a5b448ccca6c32eb`.
The machine-readable record is
[verification/proposal-final-2026-11-18.json](verification/proposal-final-2026-11-18.json).

- All **47 maintainer regression tests** passed, including source packaging,
  timing/signing failure propagation, target traversal and low-disk preservation.
- Shell syntax and modified Nix expression parsing passed.
- Static committed-source audit: **zero hard failures**, 64 shell stages and
  73 evaluated Nix stages. The 83 host-tool and 74 semantic-transform matches
  are triage candidates, not proof of absence of trust-boundary violations.
- A clean source archive preserved **all 63 symlinks**. Both unsigned and signed
  builds from its extracted source passed all **15 steps through boot-patch**.
  Strict signatures passed on all 14 downstream tools; their `__text` sections
  are identical between variants, and the seed bytes are unchanged.
- `hex0`, `hex1` and `hex2-0` built from the committed Git flake and passed
  `nix build --rebuild` determinism checks. This exercises the native Git source
  fix without relying on materialized worktree/LFS state.
- `nix flake check --no-build --all-systems` passed **evaluation only**.
- Upstream shell stages, GCC 10 helpers, signing helpers and October benchmark
  evidence were checked byte-for-byte unchanged against the upstream base.

Raw build/audit/timing logs and both early output trees are retained at
`/private/tmp/darwin-proposal-rebuild.5RwK8T/`. These are correctness smoke
builds, not controlled performance measurements.

Full GCC rebuilds require additional free disk space: the APFS container had
approximately 8.6 GiB free at integration start and 5.8 GiB after validation,
below even the review harness's 10 GiB preflight minimum.
The signed/unsigned shell harness uses a stricter 25 GiB minimum. No unrelated
build output, Nix-store path, user archive or old worktree is deleted to make
room automatically.

The project still has the host semantic-transformation and runtime-stub trust
boundaries catalogued in [BOOTSTRAP-REVIEW.md](BOOTSTRAP-REVIEW.md). Integrating
this proposal does not remove those boundaries or establish a faithful
"4 KiB plus text" bootstrap. Full C/C++ correctness and five-sample performance
claims require the documented rebuilds and evidence review; unit tests alone
cannot establish them.

### Continue after reclaiming disk space

Allow substantially more than the minimum for retained GCC checkpoints and
linker scratch data. Then run, on the otherwise idle host:

```sh
# One correctness run with per-stage evidence and a retained target:
RUNS=1 MAX_ATTEMPTS=3 KEEP_TARGET=1 ./scripts/time-shell-e2e.sh
# Or a retained unsigned/signed pair (minimum 25 GiB free):
sh scripts/bench-shell-e2e.sh /private/tmp/darwin-proposal-full-pair

# Rebuild the corrected installed utilities, no-reuse C++ checkpoint and tip:
nix build --no-link .#coreutils-boot .#gcc46-cxx .#gnu-hello-hash-comparison
```

The Nix targets above include the expensive from-seed compiler dependencies;
these have **not** been rebuilt on this branch yet. After success, collect GCC
provenance as described in the README, and run the five-sample suites before
making timing claims. Host semantic transformations and runtime stubs remain
separate implementation work, not merely missing test runs.
