# Reproducibility and audit notes

## Pinned inputs and caches

All downloaded inputs are declared in strict tab-separated manifests:

- `sources/ghc.tsv`: GHC 9.14.2 source and testsuite archives, SHA-256 and
  pinned downloads.haskell.org URLs.
- `sources/cabal-install.tsv`: cabal-install 3.16.1.0 GitHub tag archive at
  commit `8d1f5a33662be0db0654061fb53fb00e3f4417e0`, SHA-256 and codeload URL.
- `sources/bootstrap.tsv`: every Hackage tarball and numbered Cabal revision
  needed by both pinned bootstrap plans (102 records, with shared packages
  represented under both `hadrian/` and `cabal-install/` destinations).
- `sources/versions.tsv`: shared SimpleX, GHC, bootstrap GHC, cabal-install,
  and OpenBSD stable release versions consumed by the scripts.
- `sources/toolchain.tsv`: toolchain versions, source digests/commits, and
  reference OpenBSD ports snapshot audit metadata.
- `sources/chat.tsv`, `sources/mq.tsv`, and `sources/postgresql.tsv`: pinned
  SimpleX Chat, vendored and standalone SimpleXMQ, submodule replacement, and
  PostgreSQL dependency records.

`scripts/prepare-toolchain.pl` stores cache entries at `CACHE/<sha256>` and
verifies every reused entry before copying it to a private temporary file.
Archive listings and verbose metadata are checked for absolute paths,
traversal, duplicate members, unexpected multi-root layouts, special-file
types, setuid/setgid/sticky mode bits, and escaping symlink or hardlink
targets before extraction; the extracted trees are validated again before
use. The plan comparison in `prepare-toolchain.pl` rejects a missing,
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
directories created by source preparation. Build jobs clear proxy bypass
variables, set invalid proxy environment values around the bootstrap
invocations, and verify the tarball inventory before and after bootstrap.
`build-toolchain.sh` records the pinned GHC source digest, cabal-install source
digest and commit, bootstrap GHC version, OpenBSD release/channel,
architecture, and kernel in `share/simplex-toolchain/build-info.txt`, copies
the manifests, versions, adapted cabal-install plan, both toolchain patch
directories, and an `input-sha256.txt` digest list into the prefix, and writes
`build-info.txt` before validation. The sorted input list includes the source
preparation chain (`bootstrap-toolchain.sh`, `prepare-toolchain.pl`, and
`PatchResult.pm`). Compare these entries with the checkout used for the build
when investigating changes in preparation or patch handling.
`validate-toolchain.sh` writes a validation
marker bound to the build-info digest; `package-toolchain.sh` refuses to
package a stale or unvalidated prefix and writes an OpenBSD `sha256(1)`
manifest beside the compressed archive. `scripts/restore-toolchain.sh` checks
the single archive/manifest pair with `sha256 -C`, validates archive member
names, types, modes, and symlink targets before extraction, validates the
extracted tree, and moves it into a new prefix.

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

Every repository-authored workflow uses `workflow_dispatch` as its sole
trigger. There are no `push`, `pull_request`, `pull_request_target`, `schedule`,
`workflow_run`, or other automatic triggers. Every external action reference
is pinned to an immutable commit with the matching release tag in a same-line
comment so Dependabot can update both. Repository permissions default to
`contents: read`; only the explicit manual release job in `native-release.yml`
requests `contents: write` and `actions: read`, and release publication remains
disabled unless the operator selects `publish`. GitHub-managed CodeQL default
setup is configured in repository settings rather than in `.github/workflows`;
do not add an advanced CodeQL workflow while default setup is enabled, and
treat its automatic scans as a separate administrative decision from the
manual-only repository workflow policy. See [.github/SECURITY.md](../.github/SECURITY.md)
for the security policy and [security.md](security.md) for maintainer
procedures, Dependabot configuration, and administrative settings.

`.github/workflows/toolchain.yml` builds and validates the private toolchain on
stable and current amd64 OpenBSD guests and uploads read-only workflow
artifacts. `.github/workflows/native-release.yml` builds the per-channel
toolchain in a prepare job, downloads the matching archived toolchain into each
build job, and builds SimpleX Chat and SimpleXMQ with that private toolchain.
Hosted OpenBSD arm64 validation is not available in these workflows; arm64 is
supported by the scripts and requires an operator-run OpenBSD arm64 host. It is
not implied by amd64 runs.

## Static validation performed

The local host is Linux, not OpenBSD. `scripts/check-static.sh` runs syntax
checks, Perl script compilation, manifest checks, and the synthetic script
tests in `tests/run-tests.pl`; it also runs `shellcheck` and `actionlint` when
installed (`STRICT_TOOLS=1` requires them). Manual workflows run the same
static script in a read-only preflight job. Other local validation covers
SHA-256 verification, full source extraction, zero-fuzz and zero-offset patch
replay for both toolchain components and both SimpleX profiles/backends, and
parser/JSON checks for the pinned bootstrap plans. No GHC, cabal-install, or
SimpleX build was run locally. Native GHC/cabal builds, OpenBSD validation,
SimpleX runtime tests, and release publication must be reported only when
those stages actually run on OpenBSD.

The SimpleX build still depends on the Cabal package index and network unless
`SIMPLEX_OFFLINE=1` is set with a prepopulated Cabal cache. Each per-profile
Cabal configuration pins `https://hackage.haskell.org/` and selects the OpenBSD
`curl` transport, so index metadata and package tarballs use HTTPS. With
`SIMPLEX_OFFLINE=1`, `build.pl` skips `cabal update` and passes `--offline` to
Cabal. A committed freeze/index lock is still needed for complete independent
reproduction; the current source bundle records downloaded Hackage tarballs
and per-profile `SHA256SUMS` manifests, validated by `publish.pl` and bound to
`build-info.txt`.
