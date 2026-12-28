# SimpleX Chat and SimpleXMQ for OpenBSD

[Latest binaries](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)
· [Installation](docs/packaging.md)
· [Documentation](docs/README.md)

## Overview

`simplex-chat-openbsd` packages the SimpleX terminal client, message relay
and file server for OpenBSD. You can install the client without running a
server. Administrators can host either service independently.

This is an independent distribution. The SimpleX and OpenBSD projects do
not publish these packages. The build uses the base system and official
dependency packages without requiring a Ports checkout or package recipes.

## Features

- One native package installs `simplex-chat`, `smp-server`, `xftp-server`,
  their manual pages and two rc.d scripts.
- Choose local SQLCipher storage or a PostgreSQL-backed client.
- Inspect the build inputs, resolved Cabal plans, library dependencies
  and CycloneDX inventory under `/usr/local/share/simplex`.

## Supported platforms

These results describe the [first release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
and its [native checks](docs/audit.md). They do not certify later code,
later system snapshots or the expanded upstream test suites.

| OpenBSD | CPU | Storage variants | Built | Functional checks | Binaries |
| --- | --- | --- | --- | --- | --- |
| 8.0-stable | amd64 | SQLite/SQLCipher and PostgreSQL | Yes | Passed | Unsigned |
| current | amd64 | SQLite/SQLCipher and PostgreSQL | Yes | Passed | Unsigned |
| 8.0-stable | arm64 | SQLite/SQLCipher and PostgreSQL | Unverified | Unverified | None |
| current | arm64 | SQLite/SQLCipher and PostgreSQL | Unverified | Unverified | None |

On current, compare the kernel and shared libraries with the release's
build information. A newer snapshot can change the ABI. Rolling releases
require the complete amd64 matrix on the same revision. An amd64 release
may publish while native arm64 infrastructure is unavailable; emulated
arm64 results are diagnostic only and are never published. Native arm64
packages require non-emulated validation on an authorized host.

## Available packages

Choose **sqlite** for local Chat profiles. Both servers support memory
and log storage. Choose **postgresql** if Chat will use PostgreSQL or
if you need PostgreSQL server storage. The latter package retains the
other server modes. The variants install the same paths and conflict.

This rolling distribution freezes the latest upstream `master` snapshots
by full commit and archive SHA-256 for [Chat 7.2.0.1](docs/chat-update.md)
and [SimpleXMQ 7.2.2.0](docs/mq-update.md). It pairs the two latest
master snapshots even when Chat's upstream project still names an older
MQ tag; [the source review](docs/chat-update.md) records that override.
An annotated tag on `main` records the UTC publication date. For example,
`2026-12-27` maps to package version `20261227`. A second publication
that day would use `2026-12-27.1` and `20261227p1`. Upstream versions stay
independent from the OpenBSD package date.

## Installation

Check the target as an ordinary user.

```ksh
machine
sysctl -n kern.version
```

Download one matching `.tgz` and the checksum manifests from
[Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases).
Keep the original filename. Follow the
[unsigned 2026-12-27 procedure](docs/packaging.md#unsigned-release-of-2026-12-27)
only for those four packages. For a signed release, use the
[signify verification procedure](docs/packaging.md#signed-packages)
before installing with `doas pkg_add`. Stop on any verification error.

## Quick start

With the SQLite package installed, run the client under your own account.
The example creates an **unencrypted** profile. For encryption, review
[SQLCipher key handling](docs/simplex-chat.md#sqlite-profile) first.
Follow the prompts to create a profile.

```ksh
umask 077
pkg_info -L simplex-openbsd
simplex-chat --help
simplex-chat
```

For PostgreSQL, [prepare the database](docs/services.md#postgresql-storage)
first. See the [client guide](docs/simplex-chat.md) for storage and
connection options.

To host a relay, create the [service accounts](docs/services.md#service-accounts),
initialize [SMP](docs/smp-server.md) or [XFTP](docs/xftp-server.md) and
review its generated configuration. For example, after configuring SMP
and backing up any existing data, an administrator can run

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

## Building from source

Follow the [build guide](docs/building.md) for the private GHC 9.14.2
and cabal-install 3.16.1.0 toolchain. To reproduce a historical build,
start from its verified date tag and use that revision's
[inputs and caches](docs/reproducibility.md).

## Security

The server start paths use `pledge(2)` and `unveil(2)`. Chat and the
administrative commands run with the calling account's privileges.
The XFTP file worker is experimental and disabled by default.
Review the [privilege matrix](docs/privilege-separation.md) and
[report vulnerabilities privately](.github/SECURITY.md).

## Documentation

The [guide index](docs/README.md) covers installation, administration,
builds and validation. Read the [change log](CHANGELOG.md) and
[upgrade instructions](docs/packaging.md#replace-or-remove) before replacing
an installation.

## Contributing

See [Contributing](CONTRIBUTING.md) for patch conventions, static checks
and required evidence.

## License

The project's scripts, documentation, workflows and original patches
use the [BSD 3-Clause license](LICENSE). Patches and manual pages were
adapted from `net/simplex-chat` and `net/simplexmq` in the
[original work-in-progress Ports tree](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e59aed152b6cae61aedb6404b6bd67dc2bf).
Upstream code and linked libraries retain their own licenses and notices.
