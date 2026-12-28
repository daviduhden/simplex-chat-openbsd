# Reproducibility

The manifests pin upstream source archives, the separate
`haskell-openbsd` commit and digest, selected dependencies, numbered Cabal
metadata revisions and toolchain bootstrap inputs. `sources/common.project`
pins the dated Hackage `index-state`, and prepared trees retain it in
`cabal.project.local`. Build metadata records that index state, the
OpenBSD binding version/digest and all source/toolchain pins. The artifact
records the resolved plans. Bit-for-bit binary reproducibility remains
unverified.

## Rebuild a historical distribution

1. Obtain the annotated tag and its expected full distribution commit
   from the release record. Work in a separate checkout with a detached
   HEAD. Keep the original manifests, flags, patches, scripts and package
   version together. Do not refresh upstream or recalculate the date.
2. Confirm the tag type and compare the peeled commit with the release
   metadata. Substitute the actual values for both variables below.
3. Match the original OpenBSD kernel, architecture, package versions,
   toolchain, backend and build options. A newer current snapshot may
   have incompatible library versions. Save installation media and
   package repositories separately when planning a repeat build.
4. Follow the build instructions **from the tag** on an authorized host.
   Compare the new plans, version and dependency reports, source hashes,
   SBOM and binary digests with the original artifacts. Record differences
   in compiler settings, paths, link order, archive encoding and workflow
   metadata when investigating a mismatch.

```sh
set -eu
: "${TAG:?Set TAG}" "${EXPECTED_COMMIT:?Set EXPECTED_COMMIT}"
git fetch origin "refs/tags/$TAG:refs/tags/$TAG"
test "$(git cat-file -t "refs/tags/$TAG")" = tag
test "$(git rev-parse "refs/tags/$TAG^{commit}")" = "$EXPECTED_COMMIT"
git worktree add --detach "../simplex-$TAG" "$EXPECTED_COMMIT"
```

Use the [source manifests](source-manifests.md),
[patches](patches.md), [overview](overview.md) and
[offline builds](offline-builds.md) from that detached tree. Do not
pretend a later checkout or snapshot can reproduce an earlier package
without matching its recorded inputs.

## Input records

| Files under `sources/` | What to check |
| --- | --- |
| `versions.tsv` | Package revision, independent Chat and MQ versions, toolchain versions, stable release and default source epoch. |
| `chat.tsv`, `mq.tsv`, `postgresql.tsv` | Destination, SHA-256 and pinned URL for each archive or revision. Check the two MQ pins separately and require identical `haskell-openbsd` records. |
| `*.packages`, `*.project`, `common.project` | Local package selection, system libraries, backend flags and dated index state. Compare prepared `cabal.project` and `cabal.project.local` with the resolved plan. |
| `ghc.tsv`, `cabal-install.tsv`, `bootstrap.tsv` | Compiler, testsuite, Cabal and bootstrap archives and numbered Hackage revisions. |
| `toolchain.tsv`, `cabal-install.openbsd.json` | Toolchain provenance, reference Ports revisions and the adapted bootstrap plan. |
| `xftp-web.lock.json` | Locked Node dependency graph for the MQ web fixture. |

Both preparation scripts use `CACHE/<sha256>`. They check cached inputs
again before use, reject unsafe archive paths and links, inspect extracted
trees, and require [exact patch replay](patches.md). For application
builds, `source-date-epoch` or an explicit `SOURCE_DATE_EPOCH` sets
archive timestamps. This value represents source time and need not match
the UTC distribution date. The scripts normalize modes and remove
temporary build paths from recorded plans and reports. The current
`scripts/check-manifests.pl` checks the static manifest and patch
invariants; see [patches](patches.md#manifest-and-mirror-invariants).

## Offline builds

Three switches control different stages; the complete cache preparation
and command examples live in [offline builds](offline-builds.md).

| Stage | Setting | Required inputs |
| --- | --- | --- |
| Standalone source preparation | `SOURCE_OFFLINE=1` | Digest-addressed cache argument to the preparation script. |
| Private toolchain | `TOOLCHAIN_OFFLINE=1` | All toolchain and bootstrap inputs in `TOOLCHAIN_CACHE` plus installed OpenBSD bootstrap packages. Wrapper scripts map it to `SOURCE_OFFLINE`; direct `prepare-toolchain.pl` reads `SOURCE_OFFLINE`. |
| SimpleX applications | `SIMPLEX_OFFLINE=1` | `SIMPLEX_SOURCE_CACHE` or a repository-root `downloads/` directory, and a separate `SIMPLEX_CABAL_CACHE` containing a complete prepared Cabal directory. |

Use the [source cache population commands](offline-builds.md#populate-the-source-cache)
and [Cabal cache preparation](offline-builds.md#prepopulate-the-cabal-cache)
to populate and verify both caches. Keep the Cabal directory free of
credentials and unrelated personal files. `scripts/build.pl` copies the
entire directory into each private `CABAL_DIR` and supplies a new
credential-free repository configuration using the HTTPS Hackage URL and
`http-transport: curl`. Its temporary private stores are removed after
use. The per-profile tarballs in a source distribution alone cannot
reconstruct a complete Cabal index or store.

On an authorized stable builder with a validated toolchain, run:

```ksh
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
export SIMPLEX_OFFLINE=1
export SIMPLEX_CABAL_CACHE="$HOME/simplex-cabal-cache"
export SIMPLEX_SOURCE_CACHE="$HOME/simplex-source-cache"
perl scripts/build.pl stable out sqlite
```

`scripts/build.pl` sets `SOURCE_OFFLINE` from `SIMPLEX_OFFLINE` and
passes `--offline` to Cabal. Missing cache directories fail early.
Missing transitive packages may surface only during dependency resolution
or compilation. Record a successful disconnected build before claiming
offline coverage for a given target. See [offline builds](offline-builds.md#verification-and-limits)
for cache warnings, symbolic links, credentials, cleanup and diagnostics.

## Archive contents and provenance

`scripts/build.pl` produces two GNU-format tarballs and a SHA-256
manifest per variant under a variant directory named
`simplex-<package-version>-openbsd-<release>-<channel>-<architecture>-<backend>`.
It stages files under a lock, normalizes permissions to readable modes
(0755 for directories and executable files, 0644 otherwise), sets
non-symlink timestamps to the source epoch, and renames the set into
place. The [build overview](overview.md#inspect-the-output) shows the
verification command. The native `pkg_add` package is a separate
[packaging step](packaging.md).

- The runtime archive includes the three programs (`bin/`), manuals in their
  runtime `man` directory under `man1`, executable `rc.d` scripts and
  `share/simplex/`. That
  directory contains project licenses, `licenses.txt`, documentation,
  upstream manifests, `build-info.txt`, resolved plans, version and
  dynamic library reports, and `sbom.cdx.json`.
- The `-source.tar.gz` archive includes the prepared `chat/` and `mq/`
  trees, original digest-addressed `downloads/`, `plans/`,
  `build-info/`, Hackage tarballs and `hackage/{chat,mq}/SHA256SUMS`. It
  also contains `sources/`, `patches/`, `scripts/`, `tests/`, `man/`,
  `rc.d/`, `docs/`, the project README, repository instruction files and
  root `LICENSE`. To replay from this archive, use the original downloads
  in a fresh destination. The prepared trees already contain the patches
  and generated `main/cabal.project.local`, the installed
  `network/include/HsNetworkConfig.h` and `unix-time/cbits/config.h`,
  and the generated `GitCommit.hs` with the verified MQ commit.
- The source archive omits `.github/` workflow definitions and private
  skill directories. Static checks that inspect those paths therefore
  require a full repository checkout, not only the source archive.
- `build-info.txt` distinguishes the distribution commit, upstream pins,
  package version, toolchain inputs, kernel, backend, architecture,
  selected installed packages, build jobs, source epoch and workflow. A
  manual run can record `unrecorded` for the commit and `manual` for the
  workflow. Release evidence must identify the actual run and SHA.

The CycloneDX SBOM combines selected source records and unique packages
from both Cabal plans. Review license obligations separately for all
linked packages and vendored C libraries. Neither the SBOM nor a matching
checksum proves that a binary passed native tests. Publication checks the
archive allowlists, metadata, linkage, plans, hash inventories and
source/runtime agreement. Follow the
[release process](../development/release-process.md),
[release evidence](../development/release-evidence.md) and
[native packaging](packaging.md) for independent validation and
publication requirements.

## Reproducibility limits

Archive timestamps, permissions and path normalization remove common
variation, but bit-for-bit binary reproducibility has not been
established. Compiler build details, linker order, host library versions,
kernel and snapshot state, Cabal store paths and workflow metadata can
still differ between otherwise matching runs. A matching checksum proves
byte identity only for the compared artifact; it does not prove native
behavior or source authenticity. The SBOM and `licenses.txt` are
inventories, not a legal review. Record the exact target, source epoch,
toolchain, package versions, resolved plans and test evidence for every
claim, and preserve unresolved differences in historical rebuilds.
