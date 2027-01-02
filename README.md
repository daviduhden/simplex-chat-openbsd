# SimpleX Chat and SimpleXMQ for OpenBSD

[Latest release](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)
· [Installation](docs/getting-started/installation.md)
· [Documentation](docs/README.md)

## Overview

`simplex-chat-openbsd` packages the SimpleX Chat terminal client, the SMP
message relay and the XFTP file server as native OpenBSD packages. The
distribution provides reproducible source snapshots, a private GHC and
Cabal toolchain, OpenBSD process confinement and auditable build records
without requiring a Ports tree.

This is an independent distribution. The SimpleX Chat, SimpleXMQ and
OpenBSD projects do not publish or endorse these packages. The build uses
the OpenBSD base system and official dependency packages.

## Features

- One native package installs `simplex-chat`, `smp-server`,
  `xftp-server`, their manual pages and two `rc.d` service scripts.
- Choose local SQLite with optional SQLCipher encryption or a
  PostgreSQL-backed client. The PostgreSQL package also offers
  PostgreSQL storage for SMP queues and XFTP metadata.
- SMP and XFTP start paths apply `pledge(2)` and `unveil(2)` to exact
  configuration and credential files, reject writable overlaps and
  refuse set-ID execution.
- The optional XFTP file-store worker separates network and file-store
  access behind a bounded local descriptor-passing protocol. It remains
  experimental and disabled by default.
- Each build records resolved Cabal plans, dependency linkage, a
  CycloneDX SBOM, source pins and archive digests under
  `/usr/local/share/simplex`.
- Source archives include verified downloads, Hackage inputs, patches
  and build metadata for independent replay.

## Supported platforms

The historical evidence below belongs to the
[first release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
and its [native checks](docs/development/release-evidence.md). It does
not certify later code, later OpenBSD-current snapshots or newer rolling
snapshots.

| OpenBSD | Architecture | Storage | Build verified | Functional tests | Published binaries |
| --- | --- | --- | --- | --- | --- |
| 8.0-stable | amd64 | SQLite/SQLCipher | Yes (2026-12-27) | Passed (2026-12-27) | Unsigned 2026-12-27 package |
| 8.0-stable | amd64 | PostgreSQL | Yes (2026-12-27) | Passed (2026-12-27) | Unsigned 2026-12-27 package |
| current | amd64 | SQLite/SQLCipher | Yes (2026-12-27) | Passed (2026-12-27) | Unsigned 2026-12-27 package |
| current | amd64 | PostgreSQL | Yes (2026-12-27) | Passed (2026-12-27) | Unsigned 2026-12-27 package |
| 8.0-stable | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| 8.0-stable | arm64 | PostgreSQL | Unverified | Unverified | None |
| current | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| current | arm64 | PostgreSQL | Unverified | Unverified | None |

OpenBSD-current is a moving snapshot. Compare the running kernel and
shared libraries with the release's `.BUILDINFO` and linkage reports
before installing or upgrading; a newer snapshot can change the ABI.
`main` carries the current frozen rolling snapshot. Its package version is
`20270102`, with SimpleX Chat `7.2.0.1` and SimpleXMQ `7.2.2.0`.
This snapshot has not been published yet; downloadable signed packages,
native validation summaries and platform status appear in
[Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)
after validation and publication. See
[compatibility](docs/development/compatibility.md) and
[supported platforms](docs/reference/supported-platforms.md).

## Available packages

Choose **sqlite** for local Chat profiles. Both server variants support
memory and log storage. Choose **postgresql** when Chat needs PostgreSQL
or when either server needs PostgreSQL storage; that variant keeps the
memory and log modes as well. The variants install the same paths and
conflict, so install only one.

| Variant | Chat storage | SMP and XFTP storage |
| --- | --- | --- |
| `sqlite` | Local SQLCipher-backed SQLite | Memory and store logs, SQLCipher linkage |
| `postgresql` | PostgreSQL through libpq | Memory and store logs, or PostgreSQL |

Package filenames have the form
`simplex-openbsd-YYYYMMDD-obsd80-stable-amd64-sqlite.tgz`. A second
publication on the same UTC date uses `YYYYMMDDp1` and tag
`YYYY-MM-DD.1`; later revisions increment the suffix. Chat and MQ keep
their independent upstream versions.

This is a rolling distribution. It freezes selected `master` commits by
full commit and archive SHA-256, pairs the latest SimpleX Chat and
SimpleXMQ snapshots even when Chat's upstream project names an older MQ
tag, and records the choice in the
[source manifest review](docs/building/source-manifests.md). Each
publication is identified by an annotated UTC date tag on `main`.
The current frozen inputs are used with the private GHC 9.14.2 and
cabal-install 3.16.1.0 toolchain described in
[dependencies](docs/building/dependencies.md) and
[toolchain](docs/building/toolchain.md).

## Installation

Check the target host as an ordinary user before downloading a package.

```ksh
machine
uname -r
sysctl -n kern.version
```

Download the matching `.tgz`, `SHA256` and `SHA512` manifests from
[Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases).
Keep the original filename. For a signed release, verify the key
fingerprint, checksums and embedded `signify(1)` signature as described
in the [installation guide](docs/getting-started/installation.md).
The initial `2026-12-27` packages are unsigned; follow the historical
verification procedure only for those files. Stop on any verification
error.

Follow the verification and installation procedure before running
`pkg_add(1)`: a signed package requires installing the independently
verified public key under `/etc/signify`, while the historical unsigned
`2026-12-27` packages require the documented `-D unsigned`
local-directory procedure. Do not run `pkg_add` on an unverified archive.
After installation, confirm the result:

```ksh
pkg_info -L simplex-openbsd
simplex-chat --version
```

Requirements, variant selection and dependency installation are covered
in [requirements](docs/getting-started/requirements.md) and
[installation](docs/getting-started/installation.md).

## Quick start

With the `sqlite` package installed, run Chat under your own account.
This example creates an unencrypted profile; review
[SQLCipher key handling](docs/administration/simplex-chat.md#sqlite-profile)
before storing sensitive conversations.

```ksh
umask 077
simplex-chat --help
simplex-chat
```

At the Chat prompt, use `/connect` to create an invitation, share it
over an authenticated channel, and have the contact enter
`/connect INVITATION`. Use `/help` for commands and `/quit` to exit.
See the [Chat guide](docs/administration/simplex-chat.md) for profiles,
relays, transfers and Tor.

For a relay, create the
[service accounts and directories](docs/administration/services.md#service-accounts),
initialize [SMP](docs/administration/smp-server.md#first-start) or
[XFTP](docs/administration/xftp-server.md#first-start), review the
generated configuration and back up existing data before enabling a
service. The `--accept-reports` option below belongs to the current
frozen snapshot; omit it for the historical `2026-12-27` package and
follow that package's shipped manual. For example, initialize SMP:

```ksh
doas -u _simplexsmp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/smp-server init --yes --accept-reports off --disable-web -n smp.example.org'
```

Before enabling either relay, edit its generated INI to replace the
privileged port or port list (`5223,443` for SMP or `443` for XFTP) with an
unprivileged port such as `5223` or `8443`, review the remaining settings
and [move `ca.key` offline](docs/administration/services.md#certificates).
Then enable and start the service:

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

See [services](docs/administration/services.md) for certificate handling,
PostgreSQL setup, resource limits, backups and troubleshooting.

## Building from source

Follow the [build overview](docs/building/overview.md) to prepare an
authorized OpenBSD builder and build one target with the private
GHC 9.14.2 and cabal-install 3.16.1.0 toolchain. Review the
[toolchain](docs/building/toolchain.md),
[source manifests](docs/building/source-manifests.md),
[dependencies](docs/building/dependencies.md),
[patches](docs/building/patches.md) and
[offline builds](docs/building/offline-builds.md) before building.
For a historical release, start from its verified date tag and follow
[reproducibility](docs/building/reproducibility.md).

## Security

SMP and XFTP run as dedicated unprivileged accounts and apply their
`pledge(2)` and `unveil(2)` policy during `start`. The serving processes
never receive `exec`, `error`, `proc` or `id` promises. Configuration and
credential files are unveiled individually, writable/read-only overlaps
are rejected, and the path list is locked before listeners start. Chat
and administrative commands run with the calling account's privileges.

The XFTP split file-store worker is experimental, opt-in through
`SIMPLEX_PRIVSEP=1`, shares the service UID and fails closed with no
direct-access fallback. Its current evidence and pending native checks
are documented in the
[security overview](docs/security/overview.md) and
[privilege matrix](docs/security/privilege-matrix.md). A signature
authenticates a package but does not prove that its code has no
vulnerabilities.

Report suspected vulnerabilities privately as described in the
[security policy](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/SECURITY.md).

## Documentation

- [Documentation index](docs/README.md)
- [Installation and upgrading](docs/getting-started/installation.md)
- [Chat](docs/administration/simplex-chat.md),
  [SMP server](docs/administration/smp-server.md) and
  [XFTP server](docs/administration/xftp-server.md)
- [Configuration](docs/administration/configuration.md),
  [storage](docs/administration/storage.md) and
  [backups](docs/administration/backup-and-restore.md)
- [Architecture](docs/architecture/overview.md) and
  [privilege separation](docs/architecture/privilege-separation.md)
- [Security boundaries](docs/security/overview.md) and
  [sandboxing](docs/security/sandboxing.md)
- [Testing](docs/development/testing.md),
  [continuous integration](docs/development/continuous-integration.md) and
  [release process](docs/development/release-process.md)
- [Command reference](docs/reference/commands.md) and
  [manual pages](https://github.com/daviduhden/simplex-chat-openbsd/tree/main/man)

Installed packages place the human guides under
`/usr/local/share/simplex/docs` and manual pages under
`/usr/local/man/man1`.

## Contributing

See [Contributing](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/CONTRIBUTING.md) for contributor responsibilities,
review criteria, documentation maintenance, static checks and patch
replay. Security reports belong in the private vulnerability process.

## License

The project's scripts, documentation, workflows and original patches
use the [BSD 3-Clause license](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/LICENSE). Patches and manual pages were
adapted from `net/simplex-chat` and `net/simplexmq` in the
[original work-in-progress Ports tree](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e59aed152b6cae61aedb6404b6bd67dc2bf).
Upstream SimpleX and linked dependency code retain their own licenses
and notices.
