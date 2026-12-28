---
name: simplex-distribution
description: Review native packaging or prepare an explicitly authorized rolling release.
---

# Distribution

Bind verified packages to one validated commit. Read `docs/release.md`
and confirm which mutations the current user request authorizes.

## Procedure

1. Check `scripts/package-openbsd.sh`, the packing list, service files,
   login class guidance, library providers and `scripts/publish.pl`
   allowlists. Preserve the BSD-3-Clause license, third-party notices,
   plans, SBOM, pinned `haskell-openbsd` provenance and source/runtime
   bundle correspondence. Static inventories are not legal review.
   Normalize timestamps with the recorded source epoch.
2. Verify independent offline inputs. `SIMPLEX_OFFLINE=1` requires a
   populated `SIMPLEX_CABAL_CACHE` and source cache. Never mix target
   archives, compiler prefixes or commit evidence.
3. Use `perl scripts/snapshot.pl --next` to preview the version. Require
   immutable action pins, `workflow_dispatch` only and write permission
   only in publication. Never expose signing material to guests.
   Check the signed digest against the lifecycle report.
4. Only with explicit authority, use the publication workflow after
   full amd64 validation. An amd64 full-matrix release does not require
   arm64 infrastructure. Never publish QEMU or emulated arm64 packages;
   native arm64 publication requires non-emulated validation on an
   authorized host and reviewed native runner and provenance support that
   the current workflow does not yet implement. Verify local, remote,
   dispatched, manifest and annotated tag SHAs. Use a UTC YYYY-MM-DD tag
   with optional .N revision on main. Rebuild on rollover.

## Acceptance and common failures

A draft or reserved tag is not permission to overwrite it. Check every
download, size and digest before public distribution. Never release a
partial matrix or an emulated arm64 package. Return the URL and checksums
only for verified assets, or the stage and reason publication remains
blocked.
