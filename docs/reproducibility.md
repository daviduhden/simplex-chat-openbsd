# Reproducing a distribution

The manifests pin the upstream source archives, the separate
`haskell-openbsd` commit and digest, selected dependencies, Cabal metadata
revisions and toolchain bootstrap inputs. `sources/common.project` pins
the dated Hackage `index-state`, and prepared trees retain it in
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

## Input records

| Files under `sources/` | What to check |
| --- | --- |
| `versions.tsv` | Package revision, independent Chat and MQ versions, toolchain versions, stable release and default source epoch |
| `chat.tsv`, `mq.tsv`, `postgresql.tsv` | Destination, SHA-256 and pinned URL for each archive or revision. Check the two MQ pins separately and require identical `haskell-openbsd` records. |
| `*.packages`, `*.project` | Local package selection, system libraries and backend flags. Compare the prepared `cabal.project` and `cabal.project.local` with the resolved plan. |
| `ghc.tsv`, `cabal-install.tsv`, `bootstrap.tsv` | Compiler, testsuite, Cabal and bootstrap archives and numbered revisions |
| `toolchain.tsv`, `cabal-install.openbsd.json` | Toolchain provenance, reference Ports revisions and the adapted bootstrap plan |

Both preparation scripts use `CACHE/<sha256>`. They check cached inputs
again before use, reject unsafe archive paths and links, inspect extracted
trees, and require [exact patch replay](openbsd-patches.md). For the
application builds, `source-date-epoch` or an explicit `SOURCE_DATE_EPOCH`
sets archive timestamps. This value represents source time and need not
match the UTC distribution date. The scripts normalize modes and remove
temporary build paths from recorded plans and reports.

## Offline builds

Three switches control different stages.

| Stage | Setting | Required inputs |
| --- | --- | --- |
| Standalone source preparation | `SOURCE_OFFLINE=1` | Digest-addressed cache argument to the preparation script |
| Private toolchain | `TOOLCHAIN_OFFLINE=1` | All toolchain and bootstrap inputs in `TOOLCHAIN_CACHE` plus the installed OpenBSD bootstrap packages |
| SimpleX applications | `SIMPLEX_OFFLINE=1` | `SIMPLEX_SOURCE_CACHE` or a root `downloads/` directory, and a separate `SIMPLEX_CABAL_CACHE` |

Use the [preparation commands](building.md#check-the-inputs-without-compiling)
to populate and verify the source caches. Before disconnecting, provision
a dedicated Cabal directory with the matching secure Hackage index,
metadata and package archives for both profiles and the requested
backends. Keep it free of credentials and unrelated personal files.
The application build copies it into each private `CABAL_DIR` and
supplies a new repository configuration. Its temporary online stores
are removed after use. The per-profile tarballs in a source distribution
alone cannot reconstruct a complete Cabal index or store.

On an authorized stable builder with a validated toolchain, run

```ksh
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
export SIMPLEX_OFFLINE=1
export SIMPLEX_CABAL_CACHE="$HOME/simplex-cabal-cache"
export SIMPLEX_SOURCE_CACHE="$HOME/simplex-source-cache"
perl scripts/build.pl stable out sqlite
```

`build.pl` sets `SOURCE_OFFLINE` from `SIMPLEX_OFFLINE` and passes
`--offline` to Cabal. Missing cache directories fail early. Missing
transitive packages may surface only during dependency resolution or
compilation. Record a successful disconnected build before claiming
offline coverage for a given target.

## Archive contents

`scripts/build.pl` produces two GNU-format tarballs and a SHA-256
manifest per variant. The [build guide](building.md#inspect-the-output)
shows the verification command. The native `pkg_add` package is a
separate [packaging step](building.md#create-a-native-package).

- The runtime archive includes the three programs, manuals, executable
  `rc.d` scripts and `share/simplex/`. That directory contains the
  project licenses, `licenses.txt`, documentation, upstream manifests,
  `build-info.txt`, resolved plans, version and dynamic library reports,
  and `sbom.cdx.json`.
- The `-source.tar.gz` archive includes the prepared `chat/` and `mq/`
  trees, original digest-addressed `downloads/`, `plans/`, `build-info/`,
  Hackage tarballs and `hackage/{chat,mq}/SHA256SUMS`. It also contains
  `sources/`, `patches/`, `scripts/`, `tests/`, `man/`, `rc.d/`, `docs/`,
  the project README, maintenance indexes and root `LICENSE`. To replay
  from this archive use the original downloads in a fresh destination.
  The prepared trees already contain the patches.
- `build-info.txt` distinguishes the distribution commit, upstream pins,
  package version, toolchain inputs, kernel, backend, architecture,
  selected installed packages, build jobs, source epoch and workflow.
  A manual run can record `unrecorded` for the commit and `manual` for
  the workflow. Release evidence must identify the actual run and SHA.

The CycloneDX SBOM combines selected source records and unique packages
from both Cabal plans. Review license obligations separately for all
linked packages and vendored C libraries. Neither the SBOM nor a matching
checksum proves that a binary passed native tests. Publication checks
the archive allowlists, metadata, linkage, plans, hash inventories and
source/runtime agreement. Follow the [release runbook](release.md) for
the independent validation and publication requirements.
