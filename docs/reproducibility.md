# Reproducibility and audit notes

## Pinned inputs and caches

All downloaded inputs are declared in strict tab-separated manifests:

- `sources/ghc.tsv`: GHC 9.14.2 source and testsuite archives, SHA-256 and
  pinned downloads.haskell.org URLs.
- `sources/cabal-install.tsv`: cabal-install 3.16.1.0 GitHub tag archive at
  commit `8d1f5a33662be0db0654061fb53fb00e3f4417e0`, SHA-256 and codeload URL.
- `sources/bootstrap.tsv`: every Hackage tarball and numbered Cabal revision
  needed by both pinned bootstrap plans (102 records, including shared
  duplicates deduplicated across Hadrian and cabal-install destinations).
- `sources/toolchain.tsv`: toolchain versions, source digests/commits, and
  reference OpenBSD ports snapshot audit metadata.
- `sources/chat.tsv`, `sources/mq.tsv`, and `sources/postgresql.tsv`: pinned
  SimpleX Chat, vendored and standalone SimpleXMQ, submodule replacement, and
  PostgreSQL dependency records.

`scripts/prepare-toolchain.pl` stores cache entries at `CACHE/<sha256>` and
verifies every reused entry before copying it to a private temporary file.
Archive listings are checked for absolute paths, traversal, duplicate members,
unexpected multi-root layouts, special files, setuid/setgid bits, and escaping
symlinks. The plan comparison in `prepare-toolchain.pl` rejects a missing,
extra, or digest-mismatched bootstrap record relative to both pinned plans.
`SOURCE_OFFLINE=1` disables fetching and fails on missing cache entries.

`scripts/prepare-sources.pl` applies the same strict manifest, archive, cache,
and patch replay rules to SimpleX inputs. The source bundles include the
original archives and numbered Cabal revisions, and build plans record the
resolved dependency set for each variant.

## Deterministic replay

Toolchain patches are applied in sorted order within `common`, architecture,
and channel groups. `patch(1)` is invoked with `-F 0` and the script rejects
any fuzz, offset, failure, or residual reject/backup file. SimpleX patches use
the same replay contract. Patch files contain normalized relative paths and
explicit preambles describing functional intent.

Both bootstrap scripts consume only the prepopulated `_build/tarballs`
directories created by source preparation. Build jobs set invalid proxy
environment values around the bootstrap invocations so a missing tarball
fails rather than being downloaded. `build-toolchain.sh` records the pinned
GHC source digest, cabal-install source digest and commit, bootstrap GHC
version, OpenBSD release/channel, architecture, and kernel in
`share/simplex-toolchain/build-info.txt`, and copies the manifests, adapted
cabal-install plan, and both toolchain patch directories into the prefix before
packaging. `package-toolchain.sh` writes an OpenBSD `sha256(1)` manifest beside
the compressed archive.

The GHC binary distribution is installed as relocatable sibling `bin/` and
`lib/` directories with relative symlinks. Validation is repeated on a fresh
OpenBSD guest after extraction under a different private prefix path.

Exact reproduction still depends on components outside these manifests:

- the OpenBSD VM image and release/snapshot package repositories;
- installed OpenBSD build and runtime package versions;
- the compiler and linker versions of the chosen channel;
- timestamps and build metadata embedded by tools; and
- upstream Git history not covered by the pinned source archives.

The toolchain metadata and build artifacts record the versions and pins needed
to compare two runs; they do not claim bit-for-bit identical archives across
different VM snapshots or package versions.

## Workflow properties

Every workflow uses `workflow_dispatch` as its sole trigger. There are no
`push`, `pull_request`, `schedule`, `workflow_run`, or other automatic triggers.
Every action reference is pinned to an immutable commit. Repository
permissions default to `contents: read`; only the explicit manual release job
in `native-release.yml` requests `contents: write` and `actions: read`, and
release publication remains disabled unless the operator selects `publish`.

`.github/workflows/toolchain.yml` builds and validates the private toolchain on
stable and current amd64 OpenBSD guests and uploads read-only workflow
artifacts. `.github/workflows/native-release.yml` builds the per-channel
toolchain in a prepare job, downloads the matching archived toolchain into each
build job, and builds SimpleX Chat and SimpleXMQ with that private toolchain.
Hosted OpenBSD arm64 validation is not available in these workflows; arm64 is
supported by the scripts and requires an operator-run OpenBSD arm64 host. It is
not implied by amd64 runs.

## Static validation performed

The local host is Linux, not OpenBSD. Local validation covers syntax and
static checks, Perl script compilation, shell syntax, shellcheck, actionlint,
manifest parsing, SHA-256 verification, full source extraction, zero-fuzz and
zero-offset patch replay for both toolchain components and both SimpleX
profiles/backends, and parser/JSON checks for the pinned bootstrap plans. No
GHC, cabal-install, or SimpleX build was run locally. Native GHC/cabal builds,
OpenBSD validation, SimpleX runtime tests, and release publication must be
reported only when those stages actually run on OpenBSD.
