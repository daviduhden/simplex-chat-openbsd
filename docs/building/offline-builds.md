# Offline builds

Three switches control different preparation and build stages. They are
not interchangeable, and each requires caches populated in the format the
consuming script expects.

| Stage | Switch | Required inputs and behavior |
| --- | --- | --- |
| Standalone source preparation | `SOURCE_OFFLINE=1` | Direct `scripts/prepare-sources.pl` or `scripts/prepare-toolchain.pl` reads this variable. The cache argument must contain every manifest digest; missing entries fail. |
| Private toolchain | `TOOLCHAIN_OFFLINE=1` | `scripts/bootstrap-toolchain.sh` exports `SOURCE_OFFLINE=$TOOLCHAIN_OFFLINE` before calling `prepare-toolchain.pl`. Requires all toolchain and bootstrap inputs in `TOOLCHAIN_CACHE` plus the installed OpenBSD bootstrap packages. Direct `prepare-toolchain.pl` still reads `SOURCE_OFFLINE`, not `TOOLCHAIN_OFFLINE`. |
| SimpleX applications | `SIMPLEX_OFFLINE=1` | `scripts/build.pl` requires `SIMPLEX_SOURCE_CACHE` (or a repository-root `downloads/` directory when the variable is unset) and `SIMPLEX_CABAL_CACHE`. It sets `SOURCE_OFFLINE` from `SIMPLEX_OFFLINE` for source preparation and passes `--offline` to Cabal. |

All boolean switches accept only `0` or `1`. `scripts/build.pl`
requires its offline cache paths to be existing real directories and
rejects symbolic-link roots. Preparation scripts create a missing cache
path but still fail on missing entries and reject symbolic-link cache
entries. See [reproducibility](reproducibility.md) for historical rebuild
workflow and artifact provenance.

## Populate the source cache

The application source cache is a directory of regular files named by
lowercase SHA-256 digest. The initial acquisition runs online with
`SOURCE_OFFLINE` unset. Use the exact preparation script and backend so
the cache receives the union of Chat, MQ and, for PostgreSQL, overlay
archives and numbered `.cabal` revisions.

```sh
(
    set -eu
    cache="$HOME/simplex-source-cache"
    mkdir -p "$cache"
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    for profile in chat mq; do
        for backend in sqlite postgresql; do
            perl scripts/prepare-sources.pl "$profile" \
                "$work/$profile-$backend" "$cache" "$backend"
            rm -rf -- "$work/$profile-$backend"
        done
    done
)
```

A single offline run of `scripts/build.pl` selects the digests from
`sources/chat.tsv`, `sources/mq.tsv` and, for the `postgresql` backend,
`sources/postgresql.tsv`. It copies each required `CACHE/<sha256>` into
the build work tree, rejecting missing entries, symbolic links and
non-regular files. Preparing all four profile/backend combinations
provides that complete set. Cache entries are verified again on every
reuse and unsafe archive members are rejected during preparation.

Populate the separate toolchain cache with the same pattern, for each
needed channel and architecture:

```sh
work=$(mktemp -d)
perl scripts/prepare-toolchain.pl "$work/toolchain" \
    "$HOME/simplex-toolchain-cache" stable amd64
rm -rf -- "$work/toolchain" "$work"
```

Then repeat preparation with `SOURCE_OFFLINE=1` and review
[the patch diagnostics](patches.md). For a toolchain build through the
wrapper, `TOOLCHAIN_OFFLINE=1 sh scripts/build-toolchain.sh` propagates
the switch to source preparation; direct `prepare-toolchain.pl` requires
`SOURCE_OFFLINE=1`.

## Prepopulate the Cabal cache

`SIMPLEX_OFFLINE=1` needs a dedicated Cabal directory containing the
matching secure Hackage repository configuration, index metadata,
revision metadata, package archives and built store entries for both
profiles and both requested backends. The per-profile Hackage tarballs
in a source distribution alone cannot reconstruct a complete Cabal index
or store.

Run this preparation on an authorized OpenBSD host with the validated
private toolchain and matching native packages. Use the exact repository
configuration that `scripts/build.pl` writes to each private `CABAL_DIR`:

```text
-- Isolated SimpleX build configuration.
repository hackage.haskell.org
  url: https://hackage.haskell.org/
http-transport: curl
```

The following example builds the union of production dependencies into
one dedicated directory. It uses fresh prepared trees, the same
`exe:` targets and `-j` option style as `scripts/build.pl`, and the
generated `cabal.project.local` with its pinned index state.

```ksh
(
    set -eu
    export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
    export SIMPLEX_CABAL_CACHE="$HOME/simplex-cabal-cache"
    export PATH="$TOOLCHAIN_PREFIX/bin:/usr/local/bin:/usr/bin:/bin"
    unset GHC_ENVIRONMENT GHC_PACKAGE_PATH GHC_TOP_DIR \
        CABAL_CONFIG CABAL_DIR CABAL_STORE_DIR CABAL_BUILDDIR \
        CABAL_PROJECT LD_PRELOAD LD_LIBRARY_PATH \
        SOURCE_OFFLINE SIMPLEX_OFFLINE TOOLCHAIN_OFFLINE
    umask 077
    mkdir -p "$SIMPLEX_CABAL_CACHE"
    cat >"$SIMPLEX_CABAL_CACHE/config" <<'EOF'
-- Isolated SimpleX build configuration.
repository hackage.haskell.org
  url: https://hackage.haskell.org/
http-transport: curl
EOF
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    for profile in chat mq; do
        for backend in sqlite postgresql; do
            tree="$work/$profile-$backend"
            perl scripts/prepare-sources.pl "$profile" \
                "$tree" "$HOME/simplex-source-cache" "$backend"
            if [ "$profile" = chat ]; then
                programs="exe:simplex-chat"
            else
                programs="exe:smp-server exe:xftp-server"
            fi
            (
                cd "$tree/main"
                export CABAL_DIR="$SIMPLEX_CABAL_CACHE"
                cabal update
                cabal v2-build -j2 $programs
            )
            rm -rf -- "$tree"
        done
    done
)
```

Keep the complete directory. `scripts/build.pl` copies it recursively
with `cp -R` into each private per-profile, per-backend `CABAL_DIR`,
overwrites `config` with the credential-free repository settings above,
and runs `cabal v2-build --offline`; it does not copy only one profile's
store or package archive. Retain the index metadata, package archive
cache, repository cache, store entries and any package database files
created by `cabal update` and the builds. Do not prune files that an
online run would have created.

Before disconnecting, review the cache with these cautions:

- Keep all files regular or standard directories. `scripts/build.pl`
  rejects symbolic-link cache roots, the source cache rejects symlink
  entries, and its source-archive collection skips symlinked Hackage
  tarballs. Symlinks inside a Cabal directory can also make the copy
  depend on paths outside the prepared cache.
- Keep the directory free of credentials, authentication tokens, unrelated
  personal files and logs. `scripts/build.pl` copies the entire directory
  into each build work tree, and the configuration it writes contains no
  credentials. Never put a private Hackage token or `config` secret in
  the cache shared for artifacts or review.
- Do not share one online working `CABAL_DIR` with the production cache
  unless it has exactly this isolated layout. Use a fresh temporary tree
  per preparation and remove the trees after each build. `build.pl`
  removes its temporary work tree, private Cabal stores and lock after a
  build; after an interrupted run, inspect for stale
  `/var/tmp/simplex-build-*` work or `.simplex-*.lock` directories before
  cleanup, as described in the [build overview](overview.md#inspect-the-output).
- Test dependencies are not built by the production `build.pl` command.
  An executable-only store may be insufficient for native suites; see
  [dependencies](dependencies.md) and the
  [testing guide](../development/testing.md) for separate test projects
  and Node fixture caches.

## Run an offline build

On an authorized matching OpenBSD builder with a validated private
toolchain, use the same driver as an online build with the two cache
variables set:

```ksh
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
export SIMPLEX_OFFLINE=1
export SIMPLEX_CABAL_CACHE="$HOME/simplex-cabal-cache"
export SIMPLEX_SOURCE_CACHE="$HOME/simplex-source-cache"
perl scripts/build.pl stable out sqlite
```

`SIMPLEX_OFFLINE=1` sets `SOURCE_OFFLINE=1` for
`scripts/prepare-sources.pl` and passes `--offline` to Cabal. If
`SIMPLEX_SOURCE_CACHE` is unset or empty, `scripts/build.pl` falls back
to a repository-root `downloads/` directory only when that directory
exists; otherwise it fails. Missing cache directories, symlinked roots or
a missing required source digest fail early.

## Verification and limits

Missing transitive packages can surface only during dependency
resolution or compilation, even when preparation succeeds. If Cabal
reports an unavailable package, return online with the same toolchain,
system packages, project flags and index state, rebuild that exact
profile/backend combination, and retain the complete updated cache.
Recheck after disconnecting: a successful offline build proves that the
recorded target, profile, backend and cache worked without network
access; it does not prove bit-for-bit reproducibility or offline
availability for untested configurations. Record the target and a
successful disconnected build before claiming offline coverage. Run the
build in a network-isolated guest when confirming that no hidden download
occurred. See [reproducibility](reproducibility.md) for archive and
evidence limits.
