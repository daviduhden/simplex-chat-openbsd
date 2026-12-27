---
name: simplex-toolchain
description: Maintain private OpenBSD GHC and cabal-install bootstrap inputs, patches and offline caches.
---

# Toolchain

Keep bootstrap and final tools distinct. Read `docs/bootstrap.md`,
`docs/toolchain.md` and the target channel and architecture records.

## Procedure

1. Compare `sources/versions.tsv`, `sources/toolchain.tsv`,
   `sources/ghc.tsv`, `sources/cabal-install.tsv`, `sources/bootstrap.tsv`
   and `sources/cabal-install.openbsd.json`. Check Hadrian, Cabal and
   Cabal-syntax versions and each numbered Hackage revision.
2. Trace the stage boundaries in `scripts/prepare-toolchain.pl`,
   `scripts/toolchain-common.sh` and `scripts/build-toolchain.sh`.
   Replay in a fresh directory per channel and architecture. Never
   compile locally or rely on global Haskell packages.
3. Audit host override removal, absolute private `TOOLCHAIN_PREFIX`,
   external work and cache directories, linker paths, hsc2hs, C ABI,
   Template Haskell and threaded RTS probes. Keep the toolchain input
   inventory and diagnostic reuse checks aligned with changed inputs.

## Acceptance and common failures

Require matching native build, archive, restore and validation evidence
before declaring a toolchain usable. A matching version string alone
misses stale package databases and nonrelocatable paths. Report exact
inputs, replay results and missing target evidence.
