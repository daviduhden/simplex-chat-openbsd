# SimpleX Chat and SimpleXMQ for OpenBSD

[Download the latest binary release](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)

This independent project builds the Chat terminal client, SMP relay and
XFTP file server outside the OpenBSD Ports tree. The packages are maintained
here, independently of SimpleX and OpenBSD. Each rolling release freezes
both upstream master branches by commit and SHA-256. The UTC publication
date names this distribution. A second release on the same day adds
`.1` to the tag and `p1` to the numeric YYYYMMDD package version.

The current source reviews cover [Chat 7.2.0.1](docs/chat-update.md) and
[SimpleXMQ 7.2.0.2](docs/mq-update.md). Chat independently pins the same
MQ commit. Check the release assets for actual availability. Each release lists only the combinations that passed its native checks.
The first release covers OpenBSD 8.0-stable and current on amd64.
The [test inventory](docs/test-inventory.md) describes the additional
checks for future releases. The manual workflow requires the complete
amd64 matrix before booting OpenBSD arm64 under QEMU. Both architectures
must pass on one commit. No arm64 build has been verified yet.

## Choose a storage backend

- `sqlite`: Chat is compiled with SQLite/SQLCipher storage. The servers support
  memory and append-only store-log storage and are built without PostgreSQL.
- `postgresql`: Chat is compiled with PostgreSQL storage instead of
  SQLite/SQLCipher. The servers keep memory and store-log storage and can
  optionally use PostgreSQL for queue and message storage
  (`store_queues = database` and `store_messages = database`), or for XFTP file
  metadata storage (`store_files = database`). Upstream rejects mixing one
  database store with one memory/journal store.

Chat selects its storage backend at compile time, so the two Chat executables
are independent variants. Each variant records its resolved Cabal plan,
linkage report, license inventory, build metadata, and CycloneDX SBOM.
See [architecture.md](docs/architecture.md),
[audit.md](docs/audit.md), [services.md](docs/services.md),
[packaging.md](docs/packaging.md), and
[native-validation.md](docs/native-validation.md).

## Install or upgrade

The [2026-12-27 release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
is **unsigned**. See the [legacy installation instructions](docs/packaging.md#unsigned-release-of-2026-12-27)
for that release only.

For a **signed release**, download one matching `.tgz` package, `SHA256`,
`SHA512`, and `simplex-openbsd-pkg.pub` into a private directory. On current,
compare the snapshot and library versions carefully. Confirm the public key's
SHA-256 through an independent trusted channel. The expected digest is
`a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37`.

Replace `PACKAGE.tgz` with the original filename. The following commands
verify the package and add the project key to OpenBSD's system-wide package
trust store. Review [the scope of that trust](docs/packaging.md#signed-packages)
first. Stop on any failure.

```ksh
(
    set -e
    key=simplex-openbsd-pkg.pub
    test "$(sha256 -q "$key")" = a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37
    sha256 -C SHA256 PACKAGE.tgz
    sha512 -C SHA512 PACKAGE.tgz
    signify -Vz -p "$key" < PACKAGE.tgz > /dev/null
    if test -e "/etc/signify/$key"; then
        cmp "$key" "/etc/signify/$key"
    else
        doas install -o root -g wheel -m 644 "$key" /etc/signify/
    fi
    doas pkg_add ./PACKAGE.tgz
    pkg_info simplex-openbsd
)
```

Follow [service setup](docs/services.md) to create the service accounts,
initialize the servers and configure ports and storage. Enable each configured
service with `doas rcctl enable smp_server` or `doas rcctl enable xftp_server`,
then use `rcctl start` with the same name. Stop services and back up your
databases, state, files and keys before upgrading. Repeat the checks above
and use `doas pkg_add -r ./PACKAGE.tgz` for replacement. Restart each configured service
and check its logs. Disable and stop services before
`doas pkg_delete simplex-openbsd`. Preserve the data directories separately.

For a historical rebuild, check out the annotated date tag with
`git switch --detach TAG` and follow that checkout's instructions on an
authorized OpenBSD host. Keep its frozen manifests and matching caches.

## Build on an authorized OpenBSD host

On an OpenBSD 8.0-stable or OpenBSD-current host, install the official
packages for the requested variant and run the build as an unprivileged user
with `TOOLCHAIN_PREFIX` pointing at the private toolchain:

```ksh
doas pkg_add gmp libffi libiconv sqlcipher zstd dos2unix curl gtar--
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out
```

For the PostgreSQL variant, install `postgresql-client` for libpq headers,
library, and `libpq.pc` in addition to the base packages. The standalone
server PostgreSQL variant retains the upstream SQLCipher dependency for the
agent library, so `sqlcipher` remains installed for the build.

```ksh
doas pkg_add gmp libffi libiconv \
    sqlcipher postgresql-client zstd dos2unix curl gtar--
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out postgresql
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl stable out all
```

On an OpenBSD-current snapshot, use the snapshot package repository:

```ksh
doas pkg_add -Dsnap gmp libffi libiconv sqlcipher zstd dos2unix curl gtar--
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" perl scripts/build.pl current out
```

The third argument is `sqlite`, `postgresql`, or `all`; it defaults to
`sqlite`. Source preparation and builds use base-system Perl; service and VM
scripts use ksh. `build.pl` resolves `ghc` and `cabal` only from
`TOOLCHAIN_PREFIX/bin` and requires GHC 9.14.2 and cabal-install 3.16.1.0.
`BUILD_JOBS` sets Cabal parallelism (default 2). Chat and the servers use
separate temporary projects, configurations, and Cabal stores for every
backend. Output publication is guarded by a lock directory; if an interruption
leaves a `.simplex-*.lock` directory, remove it only after confirming that no
build for that variant is still running.

## Private toolchain

SimpleX is built with a private GHC 9.14.2 and cabal-install 3.16.1.0
toolchain pinned in `sources/ghc.tsv`, `sources/cabal-install.tsv`,
`sources/bootstrap.tsv`, `sources/toolchain.tsv`, and
`sources/versions.tsv`, with adapted OpenBSD patches in `patches/ghc` and
`patches/cabal-install`. The OpenBSD GHC 9.10.3 package is used only as the
bootstrap compiler; the final toolchain is installed only under
`TOOLCHAIN_PREFIX`. No GHCup, global install, or unpinned download is used for
the toolchain sources. SimpleX dependencies are resolved by Cabal subject to
the dated `index-state` in each upstream `cabal.project`; see
[reproducibility.md](docs/reproducibility.md) for remaining network and
environment assumptions and for offline builds.

Build and validate the toolchain as an unprivileged OpenBSD user:

```ksh
doas pkg_add python%3 gmake gtar-- autoconf%2.71 automake%1.16 metaauto ghc \
    gmp libffi libiconv dos2unix xz gzip bash
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
sh scripts/build-toolchain.sh
sh scripts/validate-toolchain.sh
TOOLCHAIN_OUTPUT="$HOME/toolchain-out" sh scripts/package-toolchain.sh
```

`package-toolchain.sh` refuses to package a prefix until
`validate-toolchain.sh` has written a current validation marker bound to the
build metadata and installed toolchain runtime digest. The toolchain scripts
honor `TOOLCHAIN_PREFIX`, `TOOLCHAIN_WORKDIR`, `TOOLCHAIN_CACHE`,
`TOOLCHAIN_OUTPUT`, `TOOLCHAIN_CHANNEL`, `TOOLCHAIN_ARCH`,
`TOOLCHAIN_OFFLINE`, `GHC_BUILD_JOBS`, `CABAL_BUILD_JOBS`, and
`KEEP_BUILD_DIR`. A packaged archive can be checksum-verified and extracted
into a new private prefix with `scripts/restore-toolchain.sh` before running
`validate-toolchain.sh`. See [toolchain.md](docs/toolchain.md),
[bootstrap.md](docs/bootstrap.md), [openbsd-patches.md](docs/openbsd-patches.md),
and [reproducibility.md](docs/reproducibility.md).

## Artifacts and verification

Each variant appears in a directory named
`simplex-<package-version>-openbsd-<release>-<channel>-<architecture>-<backend>` with:

- A runtime tarball containing the three executables, manual pages, `rc.d`
  scripts, the main project licenses plus the repository license, a sorted
  SHA-256 license inventory (`share/simplex/licenses.txt`), documentation under
  `share/simplex/docs/`, Cabal plans, source/backend/commit metadata in
  `share/simplex/build-info.txt`, `share/simplex/sbom.cdx.json`, version and
  dynamic-library reports, and upstream manifests. The PostgreSQL variant
  records and verifies `libpq` linkage and requires `postgresql-client` at
  runtime; the Chat PostgreSQL binary must not link SQLCipher.
- A source tarball containing the prepared Chat and SimpleXMQ trees, static
  repository inputs (sources, patches, scripts, tests, manuals, services,
  docs, README, AGENTS, LICENSE), original digest-addressed downloads,
  Hackage tarballs and per-profile `SHA256SUMS`, plans, and build metadata.
- A `sha256(1)` checksum manifest covering both tarballs. Obtain it from a
  trusted release channel.

Verify both tarballs on OpenBSD before extracting them:

```ksh
set -- ./*.sha256
test "$#" -eq 1 && test -f "$1" && sha256 -C "$1" ./*.tar.gz
```

Check the OpenBSD channel, architecture, and dynamic libraries before
installing. For -current, also compare the snapshot and library versions before
upgrading. Review `licenses.txt` and the main license texts before
redistribution. Source archive paths, download caches, SBOMs, and metadata are
validated before release. See [native packaging](docs/packaging.md),
[validation](docs/native-validation.md) and the [manual workflow
runbook](docs/release.md).

## Local validation and replay

Run static checks and script tests before committing:

```sh
sh scripts/check-static.sh
STRICT_TOOLS=1 sh scripts/check-static.sh
perl scripts/check-manifests.pl
perl tests/run-tests.pl
git diff --check
```

On OpenBSD, repeat source preparation with base-system `tar`, `patch`,
`dos2unix`, and `mandoc`. Replay toolchain and SimpleX series against fresh
trees using a SHA-256-addressed cache:

```ksh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
SOURCE_OFFLINE=1 perl scripts/prepare-toolchain.pl \
    "$work/toolchain" /path/to/toolchain-cache stable amd64
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat" /path/to/cache sqlite
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq" /path/to/cache sqlite
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat-pg" /path/to/cache postgresql
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq-pg" /path/to/cache postgresql
```

The optional fourth argument is `sqlite` or `postgresql` and defaults to
`sqlite`. Omit `SOURCE_OFFLINE=1` to allow pinned downloads during maintenance.
Every archive is verified before extraction; patch replay must complete with
zero fuzz/offset and no residual files. The full release/refresh checklist is
in [release.md](docs/release.md).

For an offline SimpleX build, set `SIMPLEX_OFFLINE=1`, point
`SIMPLEX_CABAL_CACHE` at a prepopulated Cabal directory containing the index and
package/store cache, and point `SIMPLEX_SOURCE_CACHE` at the digest-addressed
source archive cache (or keep `downloads/` in the source bundle); `build.pl`
copies them into each isolated profile cache and passes `--offline` to Cabal.
Missing cache content fails before building.
Archive timestamps use `source-date-epoch` from `sources/versions.tsv` (or an
explicit `SOURCE_DATE_EPOCH`), and temporary build paths are removed from plans
and reports. Bit-for-bit binary reproducibility remains unverified.

See [native validation](docs/native-validation.md) for per-build evidence,
test scope and remaining limitations. The package includes example INI
fragments under `/usr/local/share/simplex/docs/`. Apply them to the
configuration generated by each server's `init` command.

## Security and privileges

Report vulnerabilities privately through GitHub Private Vulnerability
Reporting:
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories/new.
Do not post vulnerability details in public issues, pull requests, or
discussions. See [.github/SECURITY.md](.github/SECURITY.md) and
[docs/security.md](docs/security.md). Published advisories are listed at
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories.

Downloaded sources are pinned by SHA-256 in `sources/*.tsv`; GitHub Actions are
pinned to immutable commits and monitored by Dependabot. Haskell/Cabal inputs
are updated by reviewing and refreshing pinned manifests and replaying patch
series. Do not commit credentials, private keys, live databases, or other
secrets. The server `start` paths use OpenBSD `pledge(2)` and `unveil(2)` with
an allowlist that never requests `exec` or `error`; the Chat client and
administrative commands are not sandboxed. See
[privilege-separation.md](docs/privilege-separation.md) for the per-executable
phase/promise/path matrix, the pinned `haskell-openbsd` bindings, and the
experimental `SIMPLEX_PRIVSEP=1` XFTP file-worker split.

## Sources, patches, and licenses

1. Review upstream commits and submodule pins in original upstream trees. Keep
   Chat's vendored SimpleXMQ pin independent of the standalone server commit.
2. Update only the necessary `sources/*.tsv` records (destination, SHA-256, URL
   separated by tabs) after verifying exact downloaded archive digests.
3. Check numbered Hackage revisions. Source preparation applies them before
   replaying patches; package lists and project flags select the local packages
   and PostgreSQL overlay while retaining each upstream `cabal.project` dated
   `index-state`. The PostgreSQL packages enable libpq's pkg-config provider on
   OpenBSD.
4. Review patches with concise technical preambles; keep zero fuzz, zero offset,
   and no residual `.rej`/`.orig` files. `check-manifests.pl` rejects unexpected
   divergence between vendored and standalone MQ patches.
5. Update `LICENSE`, README, manuals, and guides when commands, storage
   backends, services, sandbox paths, or artifact layout change.

The patches and manual pages were imported and adapted from the OpenBSD Ports
entries `net/simplex-chat` and `net/simplexmq`; see the referenced
[wip-openbsd-ports](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e5)
history for the original import context. Upstream source trees and tarballs
preserve their notices. The repository's own scripts, documentation, workflow
files, and manually authored patches are licensed under the root
[BSD-3-Clause LICENSE](LICENSE). Before redistributing artifacts, review the
obligations for vendored C libraries and all linked packages against the actual
resolved plan for each variant.
