# Release, versioning, and maintenance

This guide describes how maintainers update inputs, run the manual workflows,
and publish a release. It does not add automatic triggers or interactive
confirmation to CI.

## Upstream version policy

`sources/versions.tsv` is the single version/configuration source for scripts:
`simplex`, `ghc`, `ghc-bootstrap`, `cabal-install`, `openbsd-stable`, and
`source-date-epoch`. The pinned SimpleX snapshots and their expected behavior
are:

- Stable tags exclude alpha, beta, release-candidate, and snapshot suffixes.
  Check the upstream tag and the Cabal `version:` field; a GitHub prerelease
  label alone is not enough to classify a final version.
- Chat and standalone SimpleXMQ have independent pins and patch series. Chat's
  vendored SimpleXMQ pin must match the Chat `cabal.project` declaration or the
  reviewed replacement in `sources/chat.tsv`; standalone MQ has its own pin.
- Before changing a pin, inspect upstream changes that may supersede local
  patches, update the archive SHA-256 from the exact downloaded archive, and
  replay both `sqlite` and `postgresql` profiles with zero fuzz and offset.
- GHC 9.14.2 and cabal-install 3.16.1.0 are the compatibility baseline. Update
  them only with a reviewed bootstrap plan, adapted patches, fresh toolchain
  validation, and changed source digests. Do not update a single component in
  isolation.

As of December 23, 2026, upstream `simplex-chat` `master` declares
`7.2.0.0` at `9e9761b8` (latest stable tag `v7.1.10` is older than the pinned
Chat snapshot), while `simplexmq` `master` declares `7.2.0.1` at `9a6f7a6d`
and its `v7.2.0` tag points at that same commit; the pinned standalone snapshot
is `63690e6c`. The repository keeps the pinned reviewed snapshots until a full
manifest and patch refresh is prepared and validated, because the newer
upstream commits change patched lifecycle, sandbox, database, and test code and
cannot be adopted without a zero-fuzz replay and native build validation. Do
not invent hashes or port unpublished upstream changes without that replay.

## Change checklist

1. Read `AGENTS.md`, `CONTRIBUTING.md`, and the relevant guide under `docs/`.
2. Update only the required records in `sources/*.tsv`; verify every SHA-256
   from the downloaded archive and keep tab-separated three-column format.
3. Refresh `sources/*.packages` and `sources/*.project` when dependencies or
   backend flags change. Keep PostgreSQL overlay records out of SQLite lists.
4. Update patches in `patches/` with concise technical preambles and relative
   paths. Replay with `SOURCE_OFFLINE=1` against fresh trees for both backends.
5. Update `sources/toolchain.tsv`, `sources/ghc.tsv`, `sources/cabal-install.tsv`,
   `sources/bootstrap.tsv`, and `sources/cabal-install.openbsd.json` together
   when toolchain inputs change.
6. Update README, `.github/SECURITY.md`, manuals, and docs for user-visible or
   compatibility changes; keep the root `LICENSE` and artifact allowlists in
   sync.
7. Run static validation and tests:

   ```sh
   sh scripts/check-static.sh
   STRICT_TOOLS=1 sh scripts/check-static.sh
   perl scripts/check-manifests.pl
   perl tests/run-tests.pl
   git diff --check
   ```

8. Replay source preparation offline with a cache whose entries are named by
   SHA-256:

   ```ksh
   work=$(mktemp -d)
   trap 'rm -rf -- "$work"' EXIT
   SOURCE_OFFLINE=1 perl scripts/prepare-toolchain.pl \
       "$work/toolchain" /path/to/cache stable amd64
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat" /path/to/cache sqlite
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq" /path/to/cache sqlite
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat-pg" /path/to/cache postgresql
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq-pg" /path/to/cache postgresql
   ```

9. Commit the reviewed change, create an existing tag, and dispatch the manual
   workflows on that tag. Never dispatch publication without a tag that points
   to the reviewed commit. Publication is an explicit separate input.

## Recommended manual workflow order

1. **Build private OpenBSD toolchain** (`.github/workflows/toolchain.yml`),
   manual `workflow_dispatch`, channels `stable` and `current` on amd64. This
   builds, validates, packages, and revalidates the toolchain in fresh guests.
   It has read-only permissions and produces workflow artifacts.
2. **Build native OpenBSD binaries** (`.github/workflows/native-release.yml`),
   manual `workflow_dispatch` with `publish=false`. Preflight runs static
   validation and script tests, then the matrix builds and packages all four
   amd64 variants: stable/current x sqlite/postgresql. Inspect all artifacts,
   logs, checksums, SBOMs, linkage reports, and source bundles before release.
3. Run the native validation checklist in
   [native-validation.md](native-validation.md) on disposable amd64 and
   operator-provided arm64 guests, including PostgreSQL, sandbox, service, and
   client/server functional checks.
4. Only after those checks pass, dispatch `native-release.yml` on the same tag
   with `publish=true`. The publish job verifies tag identity, checksums,
   allowlists, licenses, SBOMs, plans, manifests, metadata, and linkage before
   creating the release. A pre-existing release for the tag is refused.

## Source bundle replay

A published source tarball contains prepared `chat/` and `mq/` trees,
`plans/`, original digest-addressed downloads under `downloads/`, Hackage
tarballs and per-profile `SHA256SUMS` under `hackage/`, the pinned manifests
and patch series, the scripts/tests/manuals/docs used for the build, and
`build-info/` metadata (including the SBOM and license inventory). Verify the
SHA-256 manifest from a trusted channel before extracting, compare
`build-info/build-info.txt` with `sources/versions.tsv` and `sources/*.tsv`,
and use `downloads/<sha256>` as a cache when replaying with
`SOURCE_OFFLINE=1`. The source bundle is an input for reproduction and review;
it does not replace independent native validation or legal license review.

## Offline SimpleX build

`SIMPLEX_OFFLINE=1` requires a prepopulated Cabal directory supplied through
`SIMPLEX_CABAL_CACHE` (an absolute directory containing the Cabal index and
store/packages cache used by Cabal's `--offline` resolution) and a
digest-addressed source archive cache supplied through `SIMPLEX_SOURCE_CACHE`
(or a repository `downloads/` directory). `build.pl` validates the cache,
copies its digest-named archive files into the isolated build work tree,
copies the Cabal directory into each profile's isolated `CABAL_DIR`, writes its
fixed HTTPS/curl repository config, propagates `SOURCE_OFFLINE=1` to
`prepare-sources.pl`, and invokes `cabal v2-build --offline`. A missing cache
fails before any build starts. Without `SIMPLEX_OFFLINE=1`, Cabal resolves
against the dated `index-state` and downloads over HTTPS; each artifact still
records its resolved plan and downloaded package tarballs. `build-info.txt`
records the `haskell-openbsd` commit alongside the SimpleX and toolchain pins,
and the runtime bundle includes `LICENSE.haskell-openbsd` as well as the
license inventory digest entry.

## Rollback and recovery

Keep the previous binaries, source bundle, configuration, offline CA keys, and
database dump. Restore the matching database/state backup and previous binary
if a migration or format change must be rolled back. Reinitializing a server
changes its identity; removing configuration does not drop PostgreSQL schemas
or databases. See [services.md](services.md) for backup and uninstall steps.
