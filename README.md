# SimpleX for OpenBSD

Builds the SimpleX Chat 7.2.0.0 terminal client and the SimpleXMQ 7.2.0.0 SMP
and XFTP servers independently of the OpenBSD Ports tree. Chat uses snapshot
`0777fb0d` with its upstream-declared vendored SimpleXMQ snapshot `ab2e289d`.
The standalone servers use snapshot `63690e6c`. Full commit IDs and
checksums are recorded in `sources/chat.tsv`, `sources/mq.tsv`, and the
PostgreSQL overlay `sources/postgresql.tsv`.

Two build variants are produced for each channel and architecture:

- `sqlite`: Chat is compiled with SQLite/SQLCipher storage. The servers support
  memory and append-only store-log storage and are built without PostgreSQL.
- `postgresql`: Chat is compiled with PostgreSQL storage instead of
  SQLite/SQLCipher. The servers support memory and store-log storage and can
  optionally use PostgreSQL for queue and message storage together
  (`store_queues = database` and `store_messages = database`), or for file
  metadata storage at runtime. Upstream rejects mixing one database store
  with one memory/journal store.

Chat selects its storage backend at compile time, so the two Chat executables
are independent variants. The standalone server PostgreSQL variant keeps all
existing memory/store-log modes available. See the [audit](docs/audit.md) and
the [installation and service guide](docs/services.md) for PostgreSQL
deployment, migrations, backups, sandbox details, and static validation status.

Local builds target OpenBSD 8.0-stable and OpenBSD-current on amd64 and arm64.
The manual workflow targets amd64. The server `start` paths apply an OpenBSD
`pledge(2)` and `unveil(2)` policy; its native validation is pending for both
channels.

## Private toolchain

SimpleX is built with a private GHC 9.14.2 and cabal-install 3.16.1.0
toolchain pinned in `sources/ghc.tsv`, `sources/cabal-install.tsv`,
`sources/bootstrap.tsv`, and `sources/toolchain.tsv`, with adapted OpenBSD
patches in `patches/ghc` and `patches/cabal-install`. Pinned versions and the
OpenBSD release are centralized in `sources/versions.tsv`. The OpenBSD GHC
9.10.3 package is used only as the bootstrap compiler; the final toolchain is
installed only under `TOOLCHAIN_PREFIX`. No GHCup, global install, or unpinned
download is used for the toolchain sources. SimpleX project dependencies are
resolved by Cabal subject to the dated `index-state` in each `cabal.project`;
see [docs/reproducibility.md](docs/reproducibility.md) for the remaining
network and environment assumptions and for `SIMPLEX_OFFLINE=1`. See
[docs/toolchain.md](docs/toolchain.md),
[docs/bootstrap.md](docs/bootstrap.md),
[docs/openbsd-patches.md](docs/openbsd-patches.md), and
[docs/reproducibility.md](docs/reproducibility.md).

Build and validate the toolchain as an unprivileged OpenBSD user:

```ksh
doas pkg_add python%3 gmake gtar-- autoconf%2.71 automake%1.16 metaauto ghc \
    gmp libffi libiconv dos2unix xz bash
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
sh scripts/build-toolchain.sh
sh scripts/validate-toolchain.sh
TOOLCHAIN_OUTPUT="$HOME/toolchain-out" sh scripts/package-toolchain.sh
```

`package-toolchain.sh` refuses to package a prefix until
`validate-toolchain.sh` has written a current validation marker. The toolchain
scripts honor `TOOLCHAIN_PREFIX`, `TOOLCHAIN_WORKDIR`,
`TOOLCHAIN_CACHE`, `TOOLCHAIN_OUTPUT`, `TOOLCHAIN_CHANNEL`,
`TOOLCHAIN_ARCH`, `TOOLCHAIN_OFFLINE`, `GHC_BUILD_JOBS`, `CABAL_BUILD_JOBS`,
and `KEEP_BUILD_DIR`. A packaged archive can also be checksum-verified and
extracted into a new private prefix before running `validate-toolchain.sh`.

## Local builds

On an up-to-date OpenBSD 8.0 system, install the official binary packages for
the requested variant (not `ghc` or `cabal-install`) and start the build with
`TOOLCHAIN_PREFIX` pointing at the private toolchain. The `curl` package
supplies the HTTPS transport for Cabal's Hackage index and package downloads;
`build.pl` writes an isolated Cabal configuration that requires it. The
default build selects the `sqlite` variant and matches the original two-argument
command line.

```ksh
doas pkg_add gmp libffi libiconv sqlcipher zstd dos2unix curl
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out
```

For the PostgreSQL variant, install `postgresql-client` for libpq headers,
library, and `libpq.pc` in addition to the base packages. The standalone
server PostgreSQL variant retains the upstream SQLCipher dependency for the
agent library, so `sqlcipher` remains installed for the build.

```ksh
doas pkg_add gmp libffi libiconv \
    sqlcipher postgresql-client zstd dos2unix curl
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out postgresql
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out all
```

On an OpenBSD-current snapshot, use the snapshot package repository.

```ksh
doas pkg_add -Dsnap gmp libffi libiconv sqlcipher zstd dos2unix curl
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl current out
```

The third argument is `sqlite`, `postgresql`, or `all`; it defaults to
`sqlite`. Run the build as an unprivileged user and use an output directory you
control. `build.pl` resolves `ghc` and `cabal` only from
`TOOLCHAIN_PREFIX/bin` and requires GHC 9.14.2 and cabal-install 3.16.1.0.
Source preparation and builds use Perl from the base system. The service and
VM scripts use ksh. `BUILD_JOBS` sets Cabal's parallelism and defaults to 2.
Chat and the servers use separate temporary projects, configurations, and
Cabal stores for every backend. If an interruption leaves a `.simplex-*.lock`
directory, remove it after confirming that no build for that variant is still
running.

Each variant appears in a subdirectory named
`simplex-7.2.0.0-openbsd-<release>-<channel>-<architecture>-<backend>` with
these files.

- A binary tarball with all three executables, manual pages, `rc.d` scripts,
  the main project licenses and a SHA-256 license inventory in
  `share/simplex/licenses.txt`, README and audit docs, Cabal plans, source
  manifests, storage backend and upstream commit pins in
  `share/simplex/build-info.txt`, and dynamic library reports. The PostgreSQL
  variant also records its `libpq` linkage in the `.ldd` reports and requires
  the `postgresql-client` package at runtime.
- A source tarball with the prepared trees, patch series, Cabal plans,
  original downloads named by SHA-256, and the tarballs downloaded by
  both Cabal stores.
- A SHA-256 manifest for both tarballs. Obtain it from a trusted release
  channel.

Verify both tarballs on OpenBSD before extracting them. Run the following in
the variant directory.

```ksh
set -- ./*.sha256
test "$#" -eq 1 && test -f "$1" && sha256 -C "$1" ./*.tar.gz
```

Check the OpenBSD channel, architecture, and dynamic libraries before
installing. For -current, also compare the snapshot and library versions
before upgrading. Review `share/simplex/licenses.txt` and the main license
texts before redistribution. Each Cabal plan records the dependency
resolution for that build. Paths under the temporary build directory are
recorded relative to that directory.

## Manual workflow

Both workflows are manually triggered with `workflow_dispatch` only; they have
no automatic push, pull request, schedule, or workflow-run triggers. The
`Build private OpenBSD toolchain` workflow builds, validates, and packages the
private GHC 9.14.2 and cabal-install 3.16.1.0 toolchain for the stable and
current amd64 guests, then validates the packaged archive in fresh guests.
`Build native OpenBSD binaries` first runs a `preflight` job with static
validation, script tests, and optional early tag validation, then a
per-channel toolchain preparation job, restores that archived toolchain into
each build guest's unprivileged private prefix, validates it, and builds the
four SimpleX variants without installing `ghc` or `cabal-install` packages.
The toolchain build steps are shared through the local composite action
`.github/actions/build-toolchain/action.yml`.

The stable variants apply `syspatch`. The -current variants install a snapshot
with `sysupgrade`. All jobs verify the kernel after reboot and build as an
unprivileged user in the guest. The update scripts are for disposable guests.
Hosted workflows cover amd64 only; arm64 is supported by the scripts on an
operator-provided OpenBSD arm64 host and is not validated by amd64 runs.

The default output is GitHub Actions artifacts named
`simplex-openbsd-<channel>-<backend>`. To publish, dispatch the workflow
manually on an existing tag and enable `publish`. The job with write access
checks the SHA-256 sums, strict archive member allowlists and types, file
modes, escaping symlinks, Cabal plans, storage backend metadata, PostgreSQL
package metadata, build commit pins, private toolchain version/source digests,
and matching source manifests across all variants. It also checks that the
remote tag still points to the dispatched commit and that a release for the tag
does not already exist. Each action reference is pinned to a full commit ID.

## Security

Report vulnerabilities privately through GitHub Private Vulnerability
Reporting:
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories/new.
Do not post vulnerability details in public issues, pull requests, or
discussions. See [.github/SECURITY.md](.github/SECURITY.md) for supported
versions, scope, and coordinated disclosure, and
[docs/security.md](docs/security.md) for maintainer procedures, dependency
handling, and GitHub security settings. Published advisories are listed at
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories.

The repository pins downloaded sources by SHA-256 in `sources/*.tsv` and pins
GitHub Actions to immutable commits. Dependabot monitors GitHub Actions and
the local composite action for version updates; Haskell/Cabal inputs are
updated by reviewing and refreshing the pinned manifests and replaying the
patch series. Do not commit credentials, private keys, or other secrets.

## Sources, patches, and licenses

1. Review the commits and submodule pins in the original upstream trees.
   Keep the SimpleXMQ commit declared by Chat independent of the standalone
   server commit.
2. Update only the necessary entries in `sources/*.tsv`. Each record
   contains a destination, SHA-256 digest, and URL separated by tabs.
   Check the SHA-256 digests before changing the manifests.
3. Check the numbered Hackage revisions. Source preparation applies them
   before replaying patches. The `*.packages` lists select the local
   source packages; the `.postgresql.packages` and `.postgresql.project`
   files select the PostgreSQL dependency set and compiler flags, while
   `sources/postgresql.tsv` pins the additional Hackage packages and
   revisions. Both the Chat and standalone MQ builds retain the upstream
   `cabal.project` index state of 2026-11-28. The PostgreSQL packages enable
   libpq's pkg-config provider on OpenBSD.
4. Run `sh scripts/check-static.sh` (and `STRICT_TOOLS=1 sh scripts/check-static.sh` when `shellcheck` and `actionlint` are installed) before replaying or building.

   Replay the toolchain and SimpleX series against fresh extractions. On
   OpenBSD, use caches you control with entries named by their SHA-256 digest.
   The toolchain inputs and adapted bootstrap plan are replayed first:

   ```ksh
   work=$(mktemp -d)
   trap 'rm -rf -- "$work"' EXIT
   SOURCE_OFFLINE=1 perl scripts/prepare-toolchain.pl \
       "$work/toolchain" /path/to/toolchain-cache stable amd64
   ```

   Then replay the SimpleX series:

   ```ksh
   work=$(mktemp -d)
   trap 'rm -rf -- "$work"' EXIT
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat" /path/to/cache
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq" /path/to/cache
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat-pg" /path/to/cache postgresql
   SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq-pg" /path/to/cache postgresql
   ```

   The optional fourth argument is `sqlite` or `postgresql` and defaults to
   `sqlite`. Omit `SOURCE_OFFLINE=1` to allow pinned sources to be downloaded
   during maintenance. The script requires fresh destination directories,
   checks archive member paths before extraction, rejects escaping symlinks and
   special files, rejects unexpected patch entries, and rejects patch fuzz
   and offsets. Review changes in transitive dependency resolution in the
   plans for every backend and channel before publishing. The dated index
   allows Cabal to resolve dependencies again. Exact reproduction also
   requires recording the system packages, compiler, transitive metadata
   revisions, and solver.
   PostgreSQL schema migrations and cryptographic behavior require native
   validation against a PostgreSQL server; this repository has not compiled
   or executed those paths.

The patches and manual pages were imported from `net/simplex-chat` and
`net/simplexmq`. The patch headers describe the purpose of each patch.
The source trees and tarballs preserve upstream notices. Before
redistributing the artifacts, review the obligations for the vendored
C libraries and all linked packages against the actual plan for each
variant. [wip-openbsd-ports](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e5)
