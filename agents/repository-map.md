# Repository map

## Top-level directories

| Path | Purpose |
| --- | --- |
| `sources/` | Frozen upstream TSV manifests, versions, Cabal projects, package lists and bootstrap plans |
| `patches/` | Mirrored Chat, MQ, GHC and cabal-install patches by component and feature |
| `scripts/` | Snapshot, preparation, build, guest, packaging, signing, publication and check helpers |
| `rc.d/` | Installed `smp_server` and `xftp_server` service scripts |
| `man/` | mdoc manuals for `simplex-chat`, `smp-server` and `xftp-server` |
| `docs/` | Human guides for installation, administration, architecture, security, building and development |
| `tests/` | Perl regression tests for repository scripts |
| `.github/` | Manual workflows, CI reporting, composite actions and security policy |
| `agents/` | Internal agent operating procedures |
| `.agents/skills/` | Task-specific skill procedures with required front matter |

## Key files

| Path | Role |
| --- | --- |
| `sources/versions.tsv` | Current versions, package date, OpenBSD stable release and source epoch |
| `sources/chat.tsv`, `sources/mq.tsv` | Pinned commits, archive digests, URLs, shared records and `haskell-openbsd` pins |
| `sources/postgresql.tsv` | PostgreSQL overlay archive pins |
| `sources/ghc.tsv`, `sources/cabal-install.tsv` | Toolchain source pins |
| `sources/bootstrap.tsv` | Bootstrap package plan |
| `sources/chat.project`, `sources/mq.project` | Base profiles and index state |
| `sources/chat.postgresql.project`, `sources/mq.postgresql.project` | PostgreSQL overlay profiles |
| `sources/common.project` | Shared Cabal settings including dated index state |
| `scripts/snapshot.pl` | Refresh, preview and date management for snapshots |
| `scripts/prepare-sources.pl` | Extract, verify, apply revisions and overlay patches for Chat or MQ |
| `scripts/prepare-toolchain.pl` | Prepare and patch GHC and cabal-install sources |
| `scripts/build.pl` | Offline application build orchestration and linkage checks |
| `scripts/publish.pl` | Candidate, tag, package and release verification and publication |
| `scripts/check-static.sh` | Full static validation wrapper |
| `scripts/check-docs.pl` | Offline documentation and policy checks |
| `scripts/check-manifests.pl` | Read-only manifest invariant checks |
| `scripts/preflight.sh` | Source hashes, patch replay and suite inspection |
| `.github/workflows/native-release.yml` | Manual application build, validation and publication |
| `.github/workflows/toolchain.yml` | Manual private toolchain build and validation |
| `.github/ci/report.py` | Record suite evidence and validate full architecture matrices |
| `.github/actions/build-toolchain/action.yml` | Composite guest toolchain build action |

## Other entry scripts

- Toolchain: `scripts/build-toolchain.sh`, `scripts/bootstrap-toolchain.sh`,
  `scripts/build-ghc.sh`, `scripts/build-cabal.sh`, `scripts/package-toolchain.sh`,
  `scripts/restore-toolchain.sh`, `scripts/toolchain-common.sh`,
  `scripts/validate-toolchain.sh`.
- Guest and native tests: `scripts/run-in-guest.pl`, `scripts/build-vm.ksh`,
  `scripts/check-vm.ksh`, `scripts/package-vm.ksh`, `scripts/upgrade-vm.ksh`,
  `scripts/toolchain-vm.ksh`, `scripts/GuestExport.pm`, `scripts/run-native-tests.sh`,
  `scripts/test-upstream.ksh`, `scripts/test-packages.sh`, `scripts/test-chat.pl`,
  `scripts/test-chat-web.sh`, `scripts/build-tests.sh`.
- Packaging and signing: `scripts/package-openbsd.sh`, `scripts/sign-package.sh`,
  `scripts/build-sbom.pl`.
- Diagnostic and reporting helper: `.github/ci/test_report.py`,
  `scripts/PatchResult.pm`.

## Build, cache and artifact locations

- `out/` is generated and ignored: candidate packages, signatures, manifests,
  SBOM, plans and flattened build outputs from guests.
- `downloads/` may hold acquired source archives; `SIMPLEX_SOURCE_CACHE`
  overrides the source cache. `SIMPLEX_CABAL_CACHE` holds the Cabal cache.
- Offline replay requires `SIMPLEX_OFFLINE=1`, `SOURCE_OFFLINE=1` where
  applicable, prepopulated cache directories and fresh destination trees not
  yet existing.
- Typical cache paths used in examples are `~/simplex-source-cache`,
  `~/simplex-toolchain-cache` and a prepopulated Cabal cache. Never mix
  targets, compiler prefixes or commit evidence.
- Temporary build trees belong under disposable `mktemp -d` directories,
  normally on `/var/tmp` in guests. Do not commit generated trees, logs or
  caches.
- Release evidence artifacts are workflow uploads named `report-*`,
  `validation-*`, `candidate-*`, `diagnostic-only-*` and `simplex-openbsd-*`.
  Only verified `simplex-openbsd-*` assets are publishable.

## Graph and details

Human directory, API and deployment details are in
[architecture overview](../docs/architecture/overview.md),
[components](../docs/architecture/components.md),
[building overview](../docs/building/overview.md) and
[docs/README.md](../docs/README.md). File ownership by task is in
[SKILLS.md](../SKILLS.md).
