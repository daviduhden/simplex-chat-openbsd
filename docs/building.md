# Build SimpleX for OpenBSD

Run these commands from a full repository checkout. The source archive
omits development files needed by the static checks. You can check manifests and
replay patches without compiling. Build on a matching OpenBSD host or
use the manually dispatched GitHub Actions workflow.
The project uses official OpenBSD packages and the base system. It does
not need a Ports checkout.

For an existing distribution, start with the [historical rebuild
instructions](reproducibility.md#rebuild-a-historical-distribution).
For a new snapshot, follow the [source review](chat-update.md) and
[release runbook](release.md) before building.

## Check the inputs without compiling

For strict validation, install Git, ksh, ShellCheck, actionlint, mandoc
and Ruby with YAML support on the review host. The scripts also use
Perl, sh, awk, sed, grep and diff. Check the full list in
[check-static.sh](../scripts/check-static.sh). The review host can be
separate from the OpenBSD build guest.

```sh
STRICT_TOOLS=1 sh scripts/check-static.sh
perl scripts/check-manifests.pl
perl tests/run-tests.pl
git diff --check
```

The static wrapper includes the manifest and script tests. The standalone
commands help isolate failures. For a fresh replay, set the two cache
paths to existing directories that contain the verified inputs. Use a new, nonexistent
path for each prepared tree. The following example checks
both application profiles and the stable amd64 toolchain.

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

For initial acquisition, omit `export SOURCE_OFFLINE=1` and ensure the
variable is unset. Preparation downloads the pinned inputs and checks
their hashes. Repeat offline and review the [patch diagnostics](openbsd-patches.md).
Repeat toolchain preparation for each target with the matching channel
and architecture. Use OpenBSD's own `tar` and `patch` in the build guest.

## Prepare the OpenBSD build host

Use an unprivileged builder with sufficient memory, data limits and
scratch space under `/var/tmp`. The disposable build guest uses the
`pbuild` login class. Record `sysctl -n kern.version`, `machine`,
`machine -a` and `pkg_info -a`. Select `stable` for OpenBSD 8.0-stable
or `current` for an OpenBSD-current snapshot. The build checks the
running kernel and detects the architecture.

Build or restore and validate the [private toolchain](toolchain.md).
Only the bootstrap stage needs OpenBSD's GHC package. Install the
application dependencies and Git as an administrator. For both variants
on stable, use

```ksh
doas pkg_add git gmp libffi libiconv sqlcipher zstd dos2unix curl gtar-- \
    postgresql-client
```

On current use the snapshot repository for all package commands.

```ksh
doas pkg_add -Dsnap -U git gmp libffi libiconv sqlcipher zstd dos2unix curl gtar-- \
    postgresql-client
```

For a SQLite-only build, omit `postgresql-client`. PostgreSQL builds
need its libpq headers, library and `libpq.pc`. The disposable PostgreSQL
build guest also installs
`postgresql-server` and `postgresql-contrib` for isolated testing.
Keep SQLCipher installed for either build.

## Build one target

Run the following as the builder from a clean checkout. Use `current`
instead of `stable` only on a matching snapshot. The default backend is
`sqlite`. Select `postgresql` for that variant alone or `all` to build
both in sequence.

```ksh
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
export BUILD_JOBS=2
DIST_COMMIT=$(git rev-parse --verify HEAD) || exit 1
export DIST_COMMIT
perl scripts/build.pl stable out all
```

`BUILD_JOBS` accepts 1 through 99. Each backend gets two isolated Cabal
projects, one for `simplex-chat` and one for `smp-server` and
`xftp-server`. The script clears host compiler, package database, loader
and Cabal overrides. Online builds run `cabal update` using HTTPS through
`curl`. For a disconnected build, [prepare both caches](reproducibility.md#offline-builds)
before running the script.

| Variant | Chat and its MQ library | Standalone SMP and XFTP |
| --- | --- | --- |
| `sqlite` | SQLite with system SQLCipher | PostgreSQL disabled |
| `postgresql` | PostgreSQL with libpq | PostgreSQL enabled alongside existing storage modes. Agent modules still use system SQLCipher. |

## Inspect the output

Each completed directory has the name
`simplex-<package-version>-openbsd-<release>-<channel>-<architecture>-<backend>`.
The script stages the files under a lock and renames the completed set
into place. It refuses to overwrite an existing destination. Check for an
active build before removing a stale `.simplex-*.lock` directory.

From one variant directory, verify both archives against a trusted
manifest before extracting them.

```ksh
set -- ./*.sha256
test "$#" -eq 1 && test -f "$1" && sha256 -C "$1"
```

Review the [archive contents and provenance](reproducibility.md#archive-contents)
and compare the three version and linkage reports with the target
system. A manual build without `DIST_RUN` skips the workflow's native
smoke step.

## Create a native package

From the repository root on the same disposable OpenBSD builder, select
one verified variant directory. The following example expects exactly
one stable SQLite build in `out/` for the running architecture. Keep
the output separate so the input retains a single checksum manifest.

```ksh
(
    set -eu
    set -- out/simplex-*-openbsd-*-stable-"$(machine)"-sqlite
    test "$#" -eq 1 && test -d "$1" || exit 1
    sh scripts/package-openbsd.sh "$1" packages
)
```

The script verifies both archives, stages the runtime and runs
`pkg_create` as the unprivileged builder. It writes an **unsigned**
`.tgz` and its `.tgz.sha256` file under `packages/`. Keep this candidate
private. Follow the [signing procedure](release.md#package-signing),
[test inventory](test-inventory.md) and [native validation guide](native-validation.md)
before distributing any packages.
