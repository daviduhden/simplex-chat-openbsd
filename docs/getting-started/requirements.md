# Requirements

## Supported systems and architectures

| OpenBSD channel | Architecture | Status |
| --- | --- | --- |
| 8.0-stable | amd64 | Built and functionally validated for the 2026-12-27 release, SQLite and PostgreSQL variants |
| current | amd64 | Built and functionally validated for the 2026-12-27 snapshot, SQLite and PostgreSQL variants |
| 8.0-stable | arm64 | Unverified, with no published binary |
| current | arm64 | Unverified, with no published binary |

OpenBSD-current is a moving snapshot. Compare the running kernel and shared
libraries with the release `.BUILDINFO` and linkage records before installing
or upgrading. A newer snapshot can change an ABI even when `uname -r` is
unchanged. The current `main` snapshot is not yet validated or published.

Emulated arm64 runs are diagnostic only and cannot establish native behavior.
See [supported platforms](../reference/supported-platforms.md) and
[compatibility](../development/compatibility.md) for the current record.

## User roles

Use an ordinary user account for Chat and a separate administrative account
with the necessary `doas` permission for package management, service accounts,
`rcctl`, PostgreSQL administration and certificate handling. The SMP and XFTP
service accounts created during setup run with `/sbin/nologin`, own only their
configuration and state, and never log in interactively.

Chat runs with the invoking user's permissions and does not apply the server
pledge/unveil policy. Keep profiles, attachments, temporary files and exports in
private directories and set `umask 077`. Running Chat as root is unnecessary.

## Base system and packages

OpenBSD base provides `pkg_add`, `pkg_delete`, `rcctl`, `doas`, `openssl` from
LibreSSL, `signify`, `netstat` and the login class tools. The package uses the
base `/usr/bin/openssl` with Ed25519 certificates because LibreSSL does not
implement ED448.

Install runtime dependencies from the official OpenBSD repositories for the
matching stable or current channel:

- Both variants: `gmp`, `libffi`, `libiconv`, `sqlcipher` and `zstd`.
- PostgreSQL variant: `postgresql-client` for libpq.
- Local PostgreSQL cluster, if used: `postgresql-server` and
  `postgresql-contrib` for `pgcrypto`; follow the package README for database
  initialization and major upgrades.

```ksh
doas pkg_add gmp libffi libiconv sqlcipher zstd
doas pkg_add postgresql-client
```

Current snapshots use the matching snapshot repository and `pkg_add -Dsnap`.
Do not mix repositories or force incompatible library versions. Package
versions alone do not prove ABI compatibility; inspect the packing list and
test on the target host.

## Storage variants

| Variant | Chat | SMP | XFTP |
| --- | --- | --- | --- |
| `sqlite` | SQLite/SQLCipher local files | Memory and store log | Memory and store log; file contents on disk |
| `postgresql` | PostgreSQL only | Memory and store log, or PostgreSQL | Memory and store log, or PostgreSQL; file contents on disk |

Choose one variant per host; the variants own the same installed paths and
conflict. Selecting `postgresql` does not convert existing SQLite profiles or
store logs. See [storage](../administration/storage.md) for formats and
migration differences.

## Disk, backup and network planning

- Size the XFTP file store below the available capacity and set
  `storage_quota` accordingly. Leave headroom for metadata, logs, temporary
  files, backups and service startup. A dedicated filesystem limits the effect
  of a full file store on other services.
- SQLite profiles need space for the databases, attachment folders and
  migration backups. Migrations may run `VACUUM`, which can need temporary
  space up to roughly the database size unless `--disable-vacuum` is used.
  Keep temporary files and download destinations on the same filesystem when
  Chat can rename completed transfers.
- PostgreSQL needs space for the cluster, write-ahead logs, indexes, temporary
  query files and dumps. Account for roles and grants separately from database
  dumps. Keep XFTP metadata and file contents together in backups.
- Keep configuration, state, file stores, CA private keys and backups
  recoverable separately. Move the CA private key offline after initialization;
  losing it prevents online certificate renewal without changing server
  identity.
- Clients need outbound DNS and TCP access to their selected SMP and XFTP
  relays, or a working SOCKS5 proxy such as Tor. Relays need inbound access to
  their configured listener ports and outbound access for proxying, resolver
  requests and webhooks if enabled. Choose unprivileged ports such as 5223 and
  8443 for the packaged services, or arrange explicit privileged-port
  redirection separately.
- The `host` setting in the server configuration is used for the printed
  address and generated site; it does not bind the listener, restrict
  interfaces or change the TLS certificate common name chosen by `init`
  (`-n`/`--fqdn` or `--ip`). Configure firewall rules and inspect the actual
  listening sockets. The packaged TCP listener binds a wildcard address on
  one family and prefers IPv4 when both resolve; on an ordinary dual-stack
  host it listens only on IPv4, with no option to request IPv6 or bind both
  families. Publish only addresses that are actually bound.

## Related guides

- [Installation](installation.md)
- [Quick start](quick-start.md)
- [Upgrading](upgrading.md)
- [Services](../administration/services.md)
- [Configuration](../administration/configuration.md)
- [Backup and restore](../administration/backup-and-restore.md)
