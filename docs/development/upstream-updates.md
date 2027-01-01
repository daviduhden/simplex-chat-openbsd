# Updating upstream snapshots

This distribution rolls forward by freezing reviewed upstream `master`
snapshots by full commit and archive SHA-256. A refresh never follows a
moving branch during preparation, compilation or publication. The helper
`scripts/snapshot.pl` updates the Chat and SimpleXMQ records and the
distribution package date. It does not replace the compatibility, patch
and replay review, and it does not refresh every pinned component.
See the [source manifest guide](../building/source-manifests.md) and
[release process](release-process.md) for the snapshot and publication
rules.

## Before refreshing

Run refreshes on `main` with a clean, synchronized checkout. The script
requires `git`, `curl`, `tar` and an authenticated `gh` CLI that can read
GitHub API data. It queries `origin` for existing date tags and the
upstream repositories over HTTPS. It resolves both upstream refs before
touching tracked inputs. It does not verify a clean working tree, does
not commit and does not check authorization; the operator is responsible
for those prerequisites.

Do not run a refresh in a detached historical tag checkout or to rebuild
an existing release. Historical rebuilds use the frozen tag, manifests
and archived sources. Do not force-push or rewrite `main`; commit normal
reviewed changes only when authorized.

## Command modes

The helper accepts exactly one of these modes:

| Mode | Branch requirement | Effect |
| --- | --- | --- |
| `--refresh` | `main` | Queries current upstream `master` commits, downloads both archives, updates Chat/SimpleXMQ manifests, versions and package date |
| `--next` | none beyond tag lookup | Prints the next package version for the current UTC date and existing remote date tags without changing files |
| `--date` | `main` | Recalculates only the package date and next unused revision in `sources/versions.tsv`; does not refresh upstream archives |

`--refresh` resolves the latest `simplex-chat/simplex-chat` and
`simplex-chat/simplexmq` `master` refs, verifies that `git ls-remote` and
the GitHub API agree on each full 40-hex commit, computes the later
upstream commit timestamp as `source-date-epoch`, downloads both codeload
tarballs with `curl`, computes SHA-256 digests and reads each Cabal
version. It rewrites:

- `sources/versions.tsv`: `chat`, `mq`, `package` and
  `source-date-epoch`;
- `sources/chat.tsv`: the `main` archive record and the paired
  `simplexmq` archive record;
- `sources/mq.tsv`: the `main` archive record.

It verifies that the Git and API master commits agree, computes the
archive digests and reads the Cabal versions before writing. It
does not update submodule records when their upstream Git links changed,
does not refresh `haskell-openbsd`, PostgreSQL overlay packages, Hackage
index state, toolchain manifests or patches. `--next` and `--date` use
`git ls-remote --refs --tags origin` to find existing date tags. The
first tag on a UTC date is `YYYY-MM-DD` and package `YYYYMMDD`; the next
revision is `YYYY-MM-DD.1` and `YYYYMMDDp1`, then `.2`/`p2` and so on.
Use `--date` after UTC midnight or a tag collision, then commit and
rebuild all affected artifacts. Never retarget or reuse a tag or draft.

## Submodule and pairing checks

GitHub source archives omit submodule contents, so the manifests carry
explicit `cbits` archive records:

- `sources/chat.tsv`: `simplexmq/cbits/*` destinations for Chat's
  vendored MQ tree;
- `sources/mq.tsv`: `main/cbits/*` destinations for standalone MQ.

`--refresh` reads the recursive upstream SimpleXMQ Git tree at the new
commit and compares the path set and Gitlink commit hashes with the
corresponding existing manifest records. It does not recompute or compare
archive SHA-256 digests for those entries. If a submodule path or commit
differs, the script exits before rewriting manifests. Review the upstream
submodule change, update the archive records and their SHA-256 digests
manually, and verify build flags for the affected native library.

Chat's upstream `cabal.project` may still name an older SimpleXMQ tag.
`--refresh` extracts that tag and prints a warning when it differs from
the latest SimpleXMQ snapshot. **The warning is not an error, and the
script still pairs the latest SimpleXMQ snapshot with both the
standalone and Chat vendored manifests.** Review API compatibility and
record the reviewed pairing override in the source manifest record and
[source manifest guide](../building/source-manifests.md). Never silently
replace a reviewed pairing or assume the two versions are compatible.

The pinned `haskell-openbsd` component is separate. It must be updated
manually in both `sources/chat.tsv` and `sources/mq.tsv` with identical
commit, digest and URL, and in `sources/versions.tsv`. Verify an
immutable commit and archive digest, review its patches and native
interfaces, and keep both profile copies synchronized. `snapshot.pl`
does not refresh this component.

## Single-component update rules

Update each component independently and preserve every other frozen pin:

- **SimpleX Chat and SimpleXMQ.** Use `--refresh` for the paired master
  snapshots when both are being reviewed together, or update manifests
  manually for a reviewed single-component change. Update the vendored
  and standalone MQ records together when MQ changes. Preserve the
  distinct Chat main archive and standalone MQ main archive.
- **OpenBSD binding.** Update the identical `haskell-openbsd` record in
  both manifests and its version in `sources/versions.tsv`. Regenerate
  affected patches and rerun all clean replays.
- **PostgreSQL overlay.** Changes to `sources/postgresql.tsv` or the
  `sources/*.postgresql.packages` and `*.project` files require digest,
  package and integration review for both server variants.
- **Hackage resolution.** Changing `index-state` in
  `sources/common.project` changes dependency resolution for every
  profile and backend. Review both resolved plans and retain metadata
  hashes.
- **Toolchain.** GHC, cabal-install and bootstrap inputs live in
  `sources/ghc.tsv`, `sources/cabal-install.tsv`,
  `sources/bootstrap.tsv`, `sources/toolchain.tsv`,
  `sources/cabal-install.openbsd.json` and the toolchain patch series.
  Refresh them with the [bootstrap guide](../building/bootstrap.md) and
  [toolchain guide](../building/toolchain.md), not `snapshot.pl`.
- **Web fixtures.** The MQ web dependency lock is
  `sources/xftp-web.lock.json`; review its changes separately from
  Haskell dependencies.
- **Never roll back a pin or tag.** Do not restore an older commit to
  avoid a patch failure, reuse an abandoned draft or retarget an existing
  date tag. Fix compatibility, patch or test failures forward in a new
  reviewed snapshot or revision.

For the current frozen snapshot, manifests identify SimpleX Chat
`7.2.0.1` at `e016808e7f5cab2f2856979b4e67a62f17122d26`, SimpleXMQ
`7.2.2.0` at `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`,
`haskell-openbsd` `3.0.0` at
`d081b2444b95a6536bc894b39dd61083e94bf340`, package `20270101`,
source epoch `1798734832`,
Hackage index state `2026-11-28T00:00:00Z`, GHC `9.14.2` and
cabal-install `3.16.1.0`. Chat's upstream `cabal.project` names MQ
`26ca36fe8a8c80bcaccad5c917f17d112c5e683b`; pairing the latest
`cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5` snapshot remains
intentional because the only difference is a CI workflow PostgreSQL
fsync change. Record current snapshot facts and any reviewed pairing
override in the [source manifest guide](../building/source-manifests.md)
and the review record when they change.

## Compatibility and patch review

Compare the new upstream commits with the previous reviewed snapshots
before building:

- Review Chat/Cabal bounds, source-repository pins, flags, modules,
  fixtures, API types, protocol ranges, SQL migrations and schema dumps.
- Review SimpleXMQ changes to SMP/XFTP protocols, stores, migrations,
  report/webhook behavior, submodule `cbits` archives and server
  confinement interfaces. The current snapshot adds `SizedBuilder`
  encoding, the internal `ntruprime` library, statement caching via
  `DBOpts.cacheStatements` and `DB.Connection.statements`, and
  metadata-preserving migration backups while retaining report opt-in,
  webhook trust-store unveiling and PostgreSQL migration
  `20261225_operator_reports`. It adds no new SQL migration, wire
  protocol version or runtime INI option.
- Review Chat adaptations to the builder API, statement cache, batched
  chat-list/current-member SQL and updated query plans, and review the
  updated `direct-sqlcipher` pin and new `base64-bytestring` fork
  (`encodeInto`) in both manifests and all package lists. The new
  `cbits/direct-sqlcipher.c` is not compiled in OpenBSD `+systemlib`
  builds.
- Compare Chat's declared MQ tag with the paired latest MQ snapshot and
  check imported client/server APIs and fixtures.
- Review numbered Hackage revisions, digests and dependency archives.
  Record ownership, license and native library implications.
- Update the [documentation index](../README.md), manuals, guides and
  version references affected by behavior or configuration changes.

Regenerate patches according to the [patch guide](../building/patches.md):
separate clean temporary trees, verified archives and numbered Cabal
revisions, `diff -up` with relative paths, short technical preamble and
`Index:` header per touched file, exact deterministic order. Remove
obsolete patches and keep shared SimpleXMQ patches mirrored between
`patches/chat/simplexmq` and `patches/mq/main` except for the standalone
Cabal project patch. Review configure headers separately. Residual
rejects, offsets, fuzz or reversed hunks block the update.

## Clean replay and validation

Run four clean source replays from fresh destinations: Chat and MQ with
both SQLite and PostgreSQL backends. Use a populated digest cache and
`SOURCE_OFFLINE=1` when verifying offline behavior. See
[building from source](../building/overview.md) and
[offline builds](../building/offline-builds.md). Inspect generated
`GitCommit.hs` in both trees, the installed configure headers and each
generated `cabal.project.local`. Keep the MQ test flags (`+slow_servers`)
and Chat test MQ flags (`-client_library`) separate from shipping plans.

Run static validation and manifest checks after replay. Replay checks
source compatibility only; they do not establish native behavior.
Validate the exact candidate commit on an authorized OpenBSD host or
manual workflow with the full required matrix for amd64, and record
remaining gaps. Native arm64 validation remains pending non-emulated
infrastructure and provenance support. See [testing](testing.md) for
entry points, suite coverage, reports and current-commit requirements.
