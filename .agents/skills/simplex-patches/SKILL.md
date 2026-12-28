---
name: simplex-patches
description: Regenerate or audit mirrored OpenBSD patches and zero-offset replay.
---

# Patches

Keep changes minimal against pristine verified inputs. Obtain a
digest-addressed cache and read the patch, offline-build and source
manifest guides first.

## Objective

Regenerate, audit and replay the mirrored OpenBSD patches so every
profile and backend applies cleanly with zero offsets, fuzz or rejects
against the recorded pristine inputs and earlier patch series.

## When to use

Use when upstream snapshots change, a patch is added, removed or
modified, Cabal metadata revisions change, replay reports diagnostics,
or mirrored Chat/simplexmq, MQ and haskell-openbsd copies need review.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the security invariants.
- Read the [patches guide](../../../docs/building/patches.md),
  [offline builds](../../../docs/building/offline-builds.md),
  [source manifests](../../../docs/building/source-manifests.md) and
  [upstream updates](../../../docs/development/upstream-updates.md).
- Obtain existing digest-addressed source caches. Do not compile,
  download into the repository or boot guests locally.
- Inspect `scripts/PatchResult.pm` and `scripts/prepare-sources.pl` to
  understand replay diagnostics and preconditions.

## Relevant files

- `patches/chat/main/`, `patches/chat/direct-sqlcipher/`,
  `patches/chat/entropy/`, `patches/chat/network/`,
  `patches/chat/unix-time/`, `patches/chat/warp/`,
  `patches/chat/simplexmq/`, `patches/chat/haskell-openbsd/`.
- `patches/mq/main/` and matching feature directories,
  `patches/mq/haskell-openbsd/`.
- `patches/ghc/common/`, `patches/cabal-install/common/`.
- `sources/chat.tsv`, `sources/mq.tsv`, `sources/ghc.tsv`,
  `sources/cabal-install.tsv`, `sources/postgresql.tsv`.
- `scripts/prepare-sources.pl`, `scripts/prepare-toolchain.pl`,
  `scripts/PatchResult.pm`, `scripts/check-manifests.pl`.

## Procedure

1. Use separate `mktemp -d` workspaces. Reconstruct the tree at the
   point of application, including submodules, normalized files,
   numbered Cabal metadata revisions and earlier patches.
2. Explain each patch's purpose. Remove superseded hunks only after
   checking upstream behavior. Use unified `diff -up` with an `Index:`
   header, relative paths and a concise technical preamble.
3. Compare `patches/chat/simplexmq/` to `patches/mq/main/` and both
   haskell-openbsd copies. Keep shared changes identical. Replay
   `scripts/prepare-sources.pl` for Chat and MQ on both backends as in
   the contributing guide. Check channel and CPU patches separately.

## Restrictions

- Static inspection and offline replay only. Never compile, boot VMs or
  run native suites locally. Never mutate cached inputs or frozen
  archives.
- Do not commit, push, dispatch, sign, tag or publish without explicit
  current authorization. Keep keys and credentials out of patches,
  logs and commits.
- Never accept offsets, fuzz, rejects, reversals or backup files and
  never weaken integrity checks to make replay pass.
- Use disjoint file ownership for parallel subagents and an independent
  reviewer for shared, security or toolchain patches.

## Checks

- Replay all four combinations offline using an existing source cache
  and fresh destination trees with `SOURCE_OFFLINE=1` and
  `scripts/prepare-sources.pl`.
- Run `perl scripts/check-manifests.pl`, `perl scripts/check-docs.pl`
  when documentation or skills change, and `git diff --check`.
- Inspect diagnostics with `scripts/PatchResult.pm`; a clean patch exit
  alone is insufficient.

## Acceptance criteria

Reject reversals, offsets, fuzz, backups and rejects. A clean patch exit
alone is insufficient. Inspect diagnostics with the rules in
`scripts/PatchResult.pm` and run `perl scripts/check-manifests.pl`.
Return a patch inventory and the four replay outcomes. Shared patches
stay identical across mirrored copies and manifests match the changed
inputs.

## Common failures

- A patch depends on a numbered Cabal revision, submodule state or
  earlier patch that was not applied during replay.
- Mirrored Chat/simplexmq and MQ changes diverge, or one haskell-openbsd
  copy is updated without the other.
- Replay output reports offset, fuzz, reversed hunks or reject files
  that were overlooked because the command exit looked clean.
- Documentation or source-review records still cite stale patch
  behavior or source revisions.

## Expected result

Return the patch inventory, changed files, the four replay outcomes
(Chat and MQ on SQLite and PostgreSQL), any separately checked channel
or CPU replay results, checks run and unresolved diagnostics. Report
missing caches or pending native validation instead of downloading or
compiling locally.
