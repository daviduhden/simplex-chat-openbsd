---
name: simplex-snapshot
description: Refresh Chat and MQ master pins or investigate a vendored MQ mismatch.
---

# Snapshot

Freeze a reproducible pair of upstream revisions. Start on `main` with a
clean view of the affected files, Git, `gh`, `curl` and archive tools.

## Objective

Record verified full upstream commits, commit dates, archive SHA-256
digests and Cabal versions for Chat and MQ, including the shared
standalone and vendored MQ records and the separately reviewed
`haskell-openbsd` pin, without losing reproducibility or compatibility.

## When to use

Use to refresh upstream Chat or MQ master snapshots, investigate a
vendored MQ mismatch, update source manifests or version records, or
review a single-component pin change while preserving other frozen
revisions.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the security invariants.
- Read [upstream updates](../../../docs/development/upstream-updates.md),
  [source manifests](../../../docs/building/source-manifests.md),
  [offline builds](../../../docs/building/offline-builds.md),
  [patches](../../../docs/building/patches.md) and the
  [OpenBSD integration](../../../docs/architecture/openbsd-integration.md).
- Confirm the current request authorizes snapshot refresh or manifest
  edits. Network refresh downloads are temporary; do not compile or boot
  guests locally.
- Have an existing source cache or eligibility to acquire downloads
  only as authorized by the task.

## Relevant files

- `sources/chat.tsv`, `sources/mq.tsv`, `sources/versions.tsv`.
- `sources/postgresql.tsv`, `sources/chat.project`,
  `sources/mq.project`, `sources/chat.postgresql.project`,
  `sources/mq.postgresql.project`, `sources/common.project`.
- `sources/chat.packages`, `sources/mq.packages`,
  `sources/chat.postgresql.packages`, `sources/mq.postgresql.packages`.
- `scripts/snapshot.pl`, `scripts/check-manifests.pl`,
  `scripts/prepare-sources.pl`, overlay inputs, licenses and
  `.github/SECURITY.md`.

## Procedure

1. Read `scripts/snapshot.pl` and the Chat and MQ TSV files. Only use
   `perl scripts/snapshot.pl --refresh` for a joint update. It rewrites
   both TSV manifests and `sources/versions.tsv`, uses the latest MQ
   master for both standalone and vendored MQ records, and reports when
   Chat's upstream `cabal.project` names a different MQ tag. Review that
   pairing instead of rolling back either project; record the override.
   For a single component, isolate the requested manifest changes and
   preserve the other frozen revisions.
2. Record both full SHAs, commit dates, source SHA-256 values and Cabal
   versions. The helper also changes the package date. Review every
   `source-repository-package` pin in both upstream `cabal.project` files;
   the helper does not refresh dependency forks such as
   `direct-sqlcipher` or `base64-bytestring`. Update their shared manifest
   records, SHA-256 digests, URLs and all affected package lists before
   replay.
3. Check Chat's original `cabal.project` and all relevant gitlinks. The
   helper only checks gitlinks in the MQ tree. Inspect the actual
   dependency and compare APIs, flags, protocol and migration changes
   before updating either profile. Record every reviewed pairing
   override, including a latest-MQ commit that is only CI-only ahead of
   Chat's declared tag. Do not equate independent pins or fall back to
   tags just to make a build pass.
4. Review `sources/chat.tsv`, `sources/mq.tsv`, `sources/versions.tsv`,
   both project files, overlay inputs, licenses and security policy.
   `haskell-openbsd` is a separately reviewed pin: update both TSV
   records identically, verify the archive commit/SHA-256 and the
   OpenBSD integration guide, and do not expect `snapshot.pl --refresh` to
   change it.
5. Record the review in the upstream-updates guide. Refresh downloads are
   temporary. Populate the cache per the offline-builds guide before
   offline replay. Use the patch procedure before requesting native
   validation.

## Restrictions

- Static inspection and authorized snapshot tooling only. Never compile,
  boot VMs or run native suites locally. Never commit downloaded tarballs
  or temporary caches.
- Do not commit, push, dispatch, sign, tag or publish without explicit
  current authorization. Current authorization for editing manifests
  does not authorize building, dispatching or releasing.
- Preserve separate upstream pins, full SHAs, strict hashes and isolated
  Chat/MQ projects. Never weaken hashes or fall back to tags.
- Use parallel subagents for independent source review with disjoint
  ownership and an independent reviewer for dependency or security
  compatibility decisions.

## Checks

- Run `perl scripts/check-manifests.pl`, `perl scripts/check-docs.pl`
  when guides or skills changed, and `git diff --check`.
- Replay both profiles and both backends offline with
  `scripts/prepare-sources.pl` and an existing source cache to confirm
  clean trees replay from the recorded hashes.
- Confirm `git` and the API agreed on each selected commit and that
  `sources/versions.tsv` and the relevant human guides match.

## Acceptance criteria

Run `perl scripts/check-manifests.pl`. Confirm that Git and the API
agreed and that clean trees replay from the recorded hashes. A moving
master ref requires an explicit new selection. Deliver the frozen
manifest diff and any unresolved compatibility decision. Both
haskell-openbsd records stay identical and separately reviewed.

## Common failures

- The latest MQ master differs from Chat's declared MQ tag and the
  mismatch is hidden by rolling back one side or falling back to a tag.
- A single-component update accidentally rewrites unrelated frozen
  revisions or the package date.
- Chat submodule gitlinks or API, protocol and migration changes were
  not inspected, or the review still cites old revisions.
- `haskell-openbsd` is changed in one manifest, changed by the helper
  without review or left out of documentation.

## Expected result

Return the frozen manifest diff, selected full commits and SHA-256
digests, recorded pairing override or compatibility decision, checks
run and any unresolved replay or compatibility blocker. State pending
native validation without claiming it was performed.
