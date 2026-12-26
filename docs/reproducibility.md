# Reproducibility and audit notes

Reproducibility here has three distinct levels:

1. **Reproducible source preparation**: pinned URL/commit and SHA-256 manifests,
   verified caches, strict archive validation, zero-fuzz/zero-offset patch
   replay, deterministic package/project selection, and no implicit downloads
   in offline mode.
2. **Recorded process and provenance**: per-variant build metadata, resolved
   Cabal plans, Hackage tarball checksum manifests, dynamic-library reports,
   toolchain source digests, source timestamps, and a generated CycloneDX SBOM.
3. **Demonstrated bit-for-bit binary reproducibility**: not yet claimed.
   OpenBSD VM images, snapshot repositories, package versions, compiler
   internals, build paths in debug metadata, and link order still need
   independent build comparison.

## Pinned inputs and caches

All downloaded inputs use strict three-column tab-separated manifests
(destination, SHA-256, URL):

- `sources/ghc.tsv`: GHC 9.14.2 source and testsuite archives from
  `downloads.haskell.org`.
- `sources/cabal-install.tsv`: cabal-install 3.16.1.0 GitHub tag archive at
  commit `8d1f5a33662be0db0654061fb53fb00e3f4417e0`.
- `sources/bootstrap.tsv`: 102 Hackage tarball and numbered Cabal revision
  records needed by the Hadrian and cabal-install bootstrap plans.
- `sources/versions.tsv`: independent package, Chat, MQ, GHC, bootstrap GHC, cabal-install,
  OpenBSD stable release, and default `source-date-epoch` values.
- `sources/toolchain.tsv`: toolchain versions, source digests/commits, license
  labels, URLs, and reference OpenBSD Ports audit snapshots.
- `sources/chat.tsv`, `sources/mq.tsv`, and `sources/postgresql.tsv`: pinned
  Chat, vendored SimpleXMQ, standalone SimpleXMQ, dependency fork, submodule
  replacement, and PostgreSQL overlay records.

`scripts/prepare-toolchain.pl` and `scripts/prepare-sources.pl` store cache
entries at `CACHE/<sha256>`, reject cache symlinks, verify every reused entry
with SHA-256 in a private copy, and write new downloads through a temporary
file and rename. Archive listings and verbose metadata are checked for
absolute paths, traversal, duplicate members, repeated separators, multi-root
layouts, unsupported/special file types, setuid/setgid/sticky modes, and
escaping symlink or hardlink targets before extraction. Extracted trees are
validated again before use; group-write and world-write bits from verified
upstream entries are cleared during extraction, and `restore-toolchain.sh`/publication reject
world-writable archive members outright. Patch replay rejects residual `.rej` and
`.orig` files. `SOURCE_OFFLINE=1` fails on a missing cache entry; it never
falls back to the network.

`scripts/check-manifests.pl` validates manifest syntax, duplicate/conflicting
destinations, shared Chat/MQ pins, PostgreSQL overlay separation from SQLite
package lists, toolchain version/digest agreement, bootstrap plan records, and
documented patch-series invariants without downloading anything.

## Deterministic preparation and packaging

Toolchain patches apply in sorted order within `common`, architecture, and
channel groups. SimpleX patches apply in sorted profile/group/file order.
`patch(1)` runs with `-F 0` and `C` locale; any fuzz, offset, failure, ignored
or reversed hunk, or residual file is fatal. Patch files use normalized
relative paths, preambles, and `Index:` headers. Numbered Hackage Cabal
revisions are applied before patches and are not rewritten by line-ending
normalization.

Preparation of upstream archives normalizes CRLF line endings in text source
files before patch replay, while preserving pinned Cabal revisions byte-exact.
`scripts/build.pl` sets archive timestamps from `source-date-epoch` in
`sources/versions.tsv` (or an explicit `SOURCE_DATE_EPOCH` override), normalizes
archive permissions, uses GNU tar format for long paths, records that value in
build metadata, keeps temporary build paths out of plans and reports, sorts
file lists in generated metadata, and uses isolated Cabal directories/stores
for each profile and backend. It writes runtime/source
tarballs under an output lock and publishes the completed set by one rename.
The private toolchain packaging path requires a validation marker bound to the
manifest digest and a deterministic runtime digest of compiler entry points,
settings, and package configuration.

Exact reproduction still depends on external inputs recorded in each build:

- the OpenBSD VM image and release/snapshot package repositories;
- installed OpenBSD build and runtime package versions (`build-info.txt`
  records the selected dependency packages);
- compiler, assembler, linker, LibreSSL, and SQLCipher versions;
- upstream Git history not covered by pinned source archives; and
- tar/zlib archive encoding details. Archives are timestamp-normalized, but
  bit-for-bit equality is not yet verified.

## Offline SimpleX build

`SIMPLEX_OFFLINE=1` requires `SIMPLEX_CABAL_CACHE` to point to a prepopulated
Cabal directory containing the index and package/store cache and
`SIMPLEX_SOURCE_CACHE` (or a repository `downloads/` directory) to hold the
digest-named source archives pinned in `sources/*.tsv`. `scripts/build.pl`
validates both caches, copies only the required source archives into the
isolated build tree, copies the Cabal directory into each profile's isolated
`CABAL_DIR`, writes its fixed HTTPS/curl repository configuration, exports
`SOURCE_OFFLINE=1` to `prepare-sources.pl`, and invokes Cabal with `--offline`.
A missing or unusable cache fails before source preparation or compilation.
Without offline mode, each profile resolves against the dated `index-state`
with HTTPS through the OpenBSD `curl` transport; the resolved plan and
downloaded Hackage tarballs are recorded in artifacts.

## Artifact provenance and SBOM

Each variant records `share/simplex/build-info.txt`, per-profile Cabal plans,
license inventories, version and `.ldd` reports, source/toolchain pins,
`source-date-epoch`, and `share/simplex/sbom.cdx.json`. The SBOM is CycloneDX
1.4 JSON generated from the pinned manifests for the selected backend plus the
unique package/version entries found in both resolved Cabal plans. It is an
inventory and provenance aid, not a legal review or build attestation.

`scripts/publish.pl` validates the SBOM JSON, its backend/artifact metadata,
and its equality between source and runtime copies; recomputes archive hashes;
checks strict runtime/source member allowlists, modes, links, symlinks, and
duplicates; verifies license inventories, manifests, plans, commit/digest pins,
toolchain metadata, Hackage checksum manifests, the digest-addressed
`downloads/` cache, version reports, and backend linkage invariants for all
three executables before any release API call. It creates an annotated tag pointing to
the dispatched commit and refuses an existing release.

## Workflow properties

Every repository-authored workflow uses `workflow_dispatch` as its sole
trigger. There are no `push`, `pull_request`, `pull_request_target`, `schedule`,
`workflow_run`, or other automatic triggers. Every external action reference is
pinned to an immutable commit with a matching release tag comment so Dependabot
can update both. Top-level permissions are `contents: read`; only the explicit
manual `publish` job in `native-release.yml` requests `contents: write` and
`actions: read`. Checkout steps disable credential persistence, every job has a
positive timeout, and concurrency serializes runs without cancelling an
in-progress build. GitHub-managed CodeQL default setup is configured in
repository settings rather than in `.github/workflows`; it is a separate
administrative decision from the repository-authored manual-only policy.

`.github/workflows/toolchain.yml` builds, packages, and validates the private
toolchain on stable and current amd64 OpenBSD guests and uploads read-only
workflow artifacts. `.github/workflows/native-release.yml` builds the matching
per-channel toolchain, restores it into each guest's private prefix, builds all
four amd64 variants, and only publishes when explicitly dispatched with
`publish=true` on main. Hosted arm64 validation is not available in
these workflows; arm64 requires an operator-provided OpenBSD host and the same
scripts. An amd64 result never implies arm64 validation.

## Static validation and native baseline

`scripts/check-static.sh` runs shell/Perl syntax checks, Perl module
compilation, manifest/package/plan consistency checks, shellcheck (including
`rc.d`), actionlint and YAML parsing when tools are installed, `mandoc -T lint`
when available, synthetic regression tests, and whitespace checks.
`STRICT_TOOLS=1` requires the optional linters present in the environment.

At commit `26c6690` on December 20, 2026, the manual hosted workflows completed
successfully on amd64 for toolchain build/validation and all four SimpleX
builds (runs `50618685551` and `50595755047`). This is compilation, packaging,
and smoke-test evidence only; PostgreSQL migrations, service/sandbox runtime
behavior, functional messaging/file transfer, reproducibility comparison, and
arm64 remain pending. Changes after that commit must be validated by new
manual workflow runs and the checklist in
[native-validation.md](native-validation.md).
