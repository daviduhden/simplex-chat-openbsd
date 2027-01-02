---
name: simplex-toolchain
description: Maintain private OpenBSD GHC and cabal-install bootstrap inputs, patches and offline caches.
---

# Toolchain

Keep bootstrap and final tools distinct. Read the bootstrap, toolchain,
offline-builds and reproducibility guides and the target channel and
architecture records.

## Objective

Maintain verified private OpenBSD GHC and cabal-install bootstrap inputs,
patches and caches so toolchains build reproducibly per channel and
architecture without global Haskell packages or host overrides.

## When to use

Use when updating GHC, GHC bootstrap, cabal-install, Hackage revisions,
Hadrian or Cabal-syntax inputs, toolchain patches, bootstrap plans,
package inventories, cache layout, or debugging toolchain validation and
stale package database issues.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the security invariants.
- Read [bootstrap](../../../docs/building/bootstrap.md),
  [toolchain](../../../docs/building/toolchain.md),
  [dependencies](../../../docs/building/dependencies.md),
  [offline builds](../../../docs/building/offline-builds.md) and
  [reproducibility](../../../docs/building/reproducibility.md).
- Confirm authorization for any input edit. Never compile or run
  toolchain builds locally; reserve native builds for authorized hosts
  or manual workflows.
- Obtain digest-addressed caches or fresh files for offline replay as
  the task permits.

## Relevant files

- `sources/versions.tsv`, `sources/toolchain.tsv`, `sources/ghc.tsv`,
  `sources/cabal-install.tsv`, `sources/bootstrap.tsv`,
  `sources/cabal-install.openbsd.json`.
- `scripts/prepare-toolchain.pl`, `scripts/toolchain-common.sh`,
  `scripts/build-toolchain.sh`, `scripts/bootstrap-toolchain.sh`,
  `scripts/build-ghc.sh`, `scripts/build-cabal.sh`,
  `scripts/package-toolchain.sh`, `scripts/restore-toolchain.sh`,
  `scripts/validate-toolchain.sh`, `scripts/toolchain-vm.ksh`.
- `patches/ghc/common/`, `patches/cabal-install/common/`.
- `.github/workflows/toolchain.yml`,
  `.github/actions/build-toolchain/action.yml`.

## Procedure

1. Compare `sources/versions.tsv`, `sources/toolchain.tsv`,
   `sources/ghc.tsv`, `sources/cabal-install.tsv`,
   `sources/bootstrap.tsv` and `sources/cabal-install.openbsd.json`.
   Check Hadrian, Cabal and Cabal-syntax versions and each numbered
   Hackage revision.
2. Trace the stage boundaries in `scripts/prepare-toolchain.pl`,
   `scripts/toolchain-common.sh` and `scripts/build-toolchain.sh`.
   Replay in a fresh directory per channel and architecture. Never
   compile locally or rely on global Haskell packages.
3. Audit host override removal, absolute private `TOOLCHAIN_PREFIX`,
   external work and cache directories, linker paths, hsc2hs, C ABI,
   Template Haskell and threaded RTS probes. Keep the toolchain input
   inventory and diagnostic reuse checks aligned with changed inputs.
   Preserve the common `require_openbsd_user` check before any work-tree
   access. The builder must own the final directory with mode 0700.
   Each parent requires trusted ownership and a sticky bit if shared
   for writing. Reject symbolic links at every level.
   Include `scripts/GuestExport.pm` in both diagnostic reuse comparisons,
   the toolchain input inventory and the required source archive files.
4. Update manifests, bootstrap plans, patches, workflow input checks,
   skill procedures and affected guides together. Review both stable and
   current channels and amd64 and arm64 records even if only one is
   being built now.

## Restrictions

- Never compile, bootstrap, boot VMs or run native toolchain validation
  locally. Only authorized OpenBSD hosts or manual workflow dispatches
  may produce native evidence.
- Do not commit, push, dispatch, sign, tag or publish without explicit
  current authorization. Do not trigger `toolchain.yml` or
  `native-release.yml` without authority.
- Do not rely on global Haskell packages, host overrides, relaxed
  hashes or nonrelocatable prefixes. Never expose secrets or credentials
  to toolchain builds.
- Use disjoint ownership for parallel subagents and independent review
  for compiler, ABI or security changes.

## Checks

- Run `perl scripts/check-manifests.pl`, `perl scripts/check-docs.pl`
  when docs or skills change, `STRICT_TOOLS=1 sh scripts/check-static.sh`
  when allowed, and `git diff --check`.
- Replay toolchain preparation offline for the affected channel and
  architecture with `SOURCE_OFFLINE=1`,
  `scripts/prepare-toolchain.pl`, existing caches and fresh
  destinations.
- Review diagnostic reuse checks for changed toolchain inputs so reused
  compilers cannot silently differ from the current revision.

## Acceptance criteria

Require matching native build, archive, restore and validation evidence
before declaring a toolchain usable. A matching version string alone
misses stale package databases and nonrelocatable paths. Report exact
inputs, replay results and missing target evidence. Manifests,
bootstrap plans, patches and guides stay synchronized.

## Common failures

- A version string matches but the restored toolchain uses stale package
  databases, absolute paths or host-specific overrides.
- Hadrian, Cabal or numbered Hackage revision drift is updated in one
  manifest or patch copy but not the others.
- Bootstrap and final tools are mixed, an architecture/channel is
  omitted, or diagnostic reuse checks no longer cover changed inputs.
- Native evidence is claimed from an offline replay or static check.

## Expected result

Return exact updated inputs and digests, channel and architecture
status, offline replay results and checks run. Distinguish missing
native build, archive, restore and validation evidence; report blockers
instead of claiming the toolchain is usable.
