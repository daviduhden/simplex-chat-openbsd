---
name: simplex-snapshot
description: Refresh Chat and MQ master pins or investigate a vendored MQ mismatch.
---

# Snapshot

Freeze a reproducible pair of upstream revisions. Start on main with a
clean view of the affected files, Git, gh, curl and archive tools.

## Procedure

1. Read `scripts/snapshot.pl` and the Chat and MQ TSV files. Only use
   `perl scripts/snapshot.pl --refresh` for a joint update. It rewrites
   both TSV manifests and `versions.tsv`, uses the latest MQ master for
   both standalone and vendored MQ records, and reports when Chat's
   upstream `cabal.project` names a different MQ tag. Review that
   pairing instead of rolling back either project; record the override.
   For a single component, isolate the requested manifest changes and
   preserve the other frozen revisions.
   Record both full SHAs, commit dates, source SHA-256 values and Cabal
   versions. The helper also changes the package date.
2. Check Chat's original `cabal.project` and all relevant gitlinks.
   The helper only checks gitlinks in the MQ tree. Inspect the
   actual dependency and compare APIs, flags, protocol and migration
   changes before updating either profile. Do not equate independent
   pins or fall back to tags just to make a build pass.
3. Review `sources/chat.tsv`, `sources/mq.tsv`, `sources/versions.tsv`,
   both project files, overlay inputs, licenses and security policy.
   `haskell-openbsd` is a separately reviewed pin: update both TSV
   records identically, verify the archive commit/SHA-256 and
   `docs/haskell-openbsd.md`, and do not expect `snapshot.pl --refresh`
   to change it. Record the review in `docs/chat-update.md` and
   `docs/mq-update.md`. Refresh downloads are temporary. Populate the
   cache per [the build guide](../../../docs/building.md) before offline
   replay. Use the patch procedure before requesting native validation.

## Acceptance and common failures

Run `perl scripts/check-manifests.pl`. Confirm that Git and the API
agreed and that clean trees replay from the recorded hashes. A moving
master ref requires an explicit new selection. Deliver the frozen
manifest diff and any unresolved compatibility decision.
