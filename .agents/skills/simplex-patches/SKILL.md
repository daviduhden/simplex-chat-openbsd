---
name: simplex-patches
description: Regenerate or audit mirrored OpenBSD patches and zero-offset replay.
---

# Patches

Keep changes minimal against pristine verified inputs. Obtain a
digest-addressed cache and read `docs/openbsd-patches.md` first.

## Procedure

1. Use separate `mktemp -d` workspaces. Reconstruct the tree at the
   point of application, including submodules, normalized files,
   numbered Cabal metadata revisions and earlier patches.
2. Explain each patch's purpose. Remove superseded hunks only after
   checking upstream behavior. Use unified `diff -up` with an
   `Index:` header, relative paths and a concise technical preamble.
3. Compare `patches/chat/simplexmq/` to `patches/mq/main/` and both
   haskell-openbsd copies. Keep shared changes identical. Replay
   `scripts/prepare-sources.pl` for Chat and MQ on both backends as in
   `CONTRIBUTING.md`. Check channel and CPU patches separately.

## Acceptance and common failures

Reject reversals, offsets, fuzz, backups and rejects. A clean patch
exit alone is insufficient. Inspect diagnostics with the rules in
`scripts/PatchResult.pm` and run `perl scripts/check-manifests.pl`.
Return a patch inventory and the four replay outcomes.
