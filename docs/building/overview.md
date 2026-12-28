# Build overview

This repository builds SimpleX Chat, the SMP relay and the XFTP file
server for OpenBSD without a Ports checkout. The unit of distribution is
one native package for one OpenBSD channel, architecture and storage
variant. Official OpenBSD packages and the base system supply the native
libraries and tools.

The build chain has four main inputs and stages:

1. Frozen archives, numbered Hackage metadata revisions and overlay
   records under `sources/` feed `scripts/prepare-sources.pl`. The script
   verifies hashes, validates archive paths, normalizes text line endings,
   replays the [patch series](patches.md) with zero offset and fuzz, and
   generates an isolated `main/cabal.project.local`.
2. A private GHC 9.14.2 and cabal-install 3.16.1.0 toolchain is built or
   restored for the target. The OpenBSD GHC 9.10.3 package is only a
   [bootstrap input](bootstrap.md). See the
   [toolchain guide](toolchain.md) for validation, packaging and restore.
3. `scripts/build.pl` runs on an unprivileged OpenBSD builder. It prepares
   Chat and MQ separately for each backend, builds with private Cabal
   stores, checks versions and dynamic linkage, and writes the runtime and
   source archives plus a SHA-256 manifest. The
   [dependencies guide](dependencies.md) describes packages and flags.
4. `scripts/package-openbsd.sh` creates an unsigned native package on a
   matching disposable guest. Signing happens on a separate dedicated
   runner, followed by fresh-guest tests and publication. See
   [native packaging](packaging.md).

## Host roles

| Role | Host requirements and responsibilities |
| --- | --- |
| Review and static host | Any POSIX host with Git, Perl, sh, awk, sed, grep and diff. Strict mode also needs ksh, ShellCheck, actionlint, mandoc and Ruby with YAML support. Checks inputs without downloading or compiling. |
| Replay host | Any POSIX host with trusted digest-addressed caches and the OpenBSD preparation tools (`tar`, `patch`, `dos2unix`, `xz`, `gzip`, `ftp` or a wrapper). Replays archives and patches without compiling. |
| OpenBSD builder | Matching OpenBSD release or current snapshot and architecture, an unprivileged account, sufficient memory and `/var/tmp` space, installed runtime/build packages and a validated private toolchain. Builds archives with `scripts/build.pl`. |
| Packaging guest | Disposable OpenBSD system with the same release and architecture as the variant. The workflow wrapper runs as root only to stage files and call `su -l simplexbuild`; `scripts/package-openbsd.sh` runs as the unprivileged builder and uses only official package tools. |
| Signing runner | Dedicated runner in the protected `package-signing` environment, limited to `main`. Only this runner receives the secret key. Build guests, logs and commits never contain signing material. |

## Check inputs without compiling

Static checks require a full repository checkout. The published source
archive includes build inputs and repository instruction files, but
omits `.github/` workflow files and private skill directories, so checks
that inspect those paths cannot run from it.

For strict validation, install Git, ksh, ShellCheck, actionlint, mandoc
and Ruby with YAML support. The base tools are Perl, sh, awk, sed, grep
and diff; see `scripts/check-static.sh` for the complete list. The review
host can be separate from the OpenBSD builder.

```sh
perl scripts/check-docs.pl
STRICT_TOOLS=1 sh scripts/check-static.sh
perl scripts/check-manifests.pl
perl tests/run-tests.pl
git diff --check
```

The static wrapper includes documentation, manifest and script tests.
The standalone commands help isolate failures. To replay inputs without
network access, point each preparation task at an existing cache and a
new, nonexistent destination directory. This example checks both
application profiles and the stable amd64 toolchain.

```sh
(
    set -eu
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    export SOURCE_OFFLINE=1
    perl scripts/prepare-toolchain.pl "$work/toolchain" \
        "$HOME/simplex-toolchain-cache" stable amd64
    for profile in chat mq; do
        for backend in sqlite postgresql; do
            perl scripts/prepare-sources.pl "$profile" \
                "$work/$profile-$backend" "$HOME/simplex-source-cache" "$backend"
        done
    done
)
```

For initial acquisition, unset `SOURCE_OFFLINE` so the scripts download
the pinned inputs and verify their hashes. Populate the caches with the
[offline build procedure](offline-builds.md), then repeat with offline
mode enabled. Review patch diagnostics with [the patch guide](patches.md)
and the [source manifests](source-manifests.md). Repeat toolchain
preparation for each target and use OpenBSD's own `tar` and `patch` in
the build guest.

## Prepare the OpenBSD build host

Use an unprivileged builder with sufficient memory, data limits and
scratch space under `/var/tmp`. The disposable workflow guest uses the
`pbuild` login class because the default class limits data size too low
for large Chat modules. Record `sysctl -n kern.version`, `machine`,
`machine -a` and `pkg_info -a`. Select `stable` for OpenBSD 8.0-stable or
`current` for an OpenBSD-current snapshot; the build checks the running
kernel and detects the architecture.

Build or restore and validate the [private toolchain](toolchain.md).
Only the bootstrap stage needs OpenBSD's GHC package. Install the
application dependencies and Git as an administrator. For both variants
on stable, use:

```ksh
doas pkg_add git gmp libffi libiconv sqlcipher zstd dos2unix curl gtar-- \
    postgresql-client
```

On current, use the snapshot repository for all package commands:

```ksh
doas pkg_add -Dsnap -U git gmp libffi libiconv sqlcipher zstd dos2unix curl gtar-- \
    postgresql-client
```

For a SQLite-only build, omit `postgresql-client`. PostgreSQL builds need
its libpq headers, library and `libpq.pc`. The disposable PostgreSQL test
guest also installs `postgresql-server` and `postgresql-contrib` for
isolated testing. Keep SQLCipher installed for either build.

## Build one target

Run as the unprivileged builder from a clean checkout on a matching
OpenBSD host. Use `current` instead of `stable` only on a matching
snapshot. The default backend is `sqlite`; select `postgresql` for that
variant alone or `all` to build both in sequence.

```ksh
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
export BUILD_JOBS=2
DIST_COMMIT=$(git rev-parse --verify HEAD) || exit 1
export DIST_COMMIT
perl scripts/build.pl stable out all
```

A clean tree is a procedural requirement, not an enforced check:
`scripts/build.pl` copies the current repository inputs into the source
archive and records `DIST_COMMIT` verbatim in `build-info.txt` without
verifying it against the checkout. If `DIST_COMMIT` is unset, the record
is `unrecorded`. `DIST_RUN` is also recorded verbatim as `Workflow` (or
`manual` when unset); when set, `build.pl` also runs
`scripts/run-native-tests.sh` against the staged binaries. Release
evidence must identify the actual dispatched run and commit.

`BUILD_JOBS` accepts 1 through 99. Each backend gets two isolated Cabal
projects, one for `simplex-chat` and one for `smp-server` and
`xftp-server`. The script clears host compiler, package database, loader,
XDG and Cabal overrides. Online builds write a credential-free Hackage
repository configuration using `https://hackage.haskell.org/` with
`http-transport: curl` and run `cabal update`; offline builds require
prepared caches, as described in [offline builds](offline-builds.md).

`scripts/build.pl` does not validate the toolchain's `validated.info`
marker or metadata. It checks that `ghc` and `cabal` resolve from
`TOOLCHAIN_PREFIX/bin`, that both report the versions in
`sources/versions.tsv`, and that `ghc --print-libdir` stays inside the
resolved prefix, in addition to required tool availability. Restore and
validate the toolchain separately before building.

| Variant | Chat and its MQ library | Standalone SMP and XFTP |
| --- | --- | --- |
| `sqlite` | SQLite with system SQLCipher | PostgreSQL disabled; system SQLCipher remains linked |
| `postgresql` | PostgreSQL with libpq; no SQLCipher linkage | PostgreSQL enabled alongside memory and log modes; system SQLCipher remains linked for the agent modules |

## Inspect the output

Each completed directory is named
`simplex-<package-version>-openbsd-<release>-<channel>-<architecture>-<backend>`.
The script stages files under a lock directory and renames the completed
set into place. It refuses to overwrite an existing destination. Check
for an active build before removing a stale `.simplex-*.lock` directory.

From one variant directory, verify both archives against the trusted
manifest before extracting them:

```ksh
set -- ./*.sha256
test "$#" -eq 1 && test -f "$1" && sha256 -C "$1"
```

Review the [archive contents and provenance](reproducibility.md#archive-contents-and-provenance)
and compare the three version and linkage reports under
`share/simplex/` with the target system. A manual build without
`DIST_RUN` skips the native smoke step.

## Create a native package

From the repository root on the same disposable OpenBSD builder, select
one verified variant directory. This example expects exactly one stable
SQLite build in `out/` for the running architecture. Keep the output
separate so the input retains a single checksum manifest.

```ksh
(
    set -eu
    set -- out/simplex-*-openbsd-*-stable-"$(machine)"-sqlite
    test "$#" -eq 1 && test -d "$1" || exit 1
    sh scripts/package-openbsd.sh "$1" packages
)
```

The script verifies both archives, validates the runtime archive and
stages the payload for `pkg_create` as the unprivileged builder. It
writes an unsigned `.tgz` and its `.tgz.sha256` manifest under
`packages/`. Keep this candidate private. Follow
[native packaging](packaging.md) for the full lifecycle and
[the release process](../development/release-process.md) for signing,
validation gates and publication. See the
[testing guide](../development/testing.md) and
[release evidence](../development/release-evidence.md) for required
native checks.
