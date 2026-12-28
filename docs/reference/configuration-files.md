# Configuration files

This page indexes configuration inputs in the checkout and files created
or read by the installed package. Operational setup, PostgreSQL roles,
certificates and recovery are covered in the
[configuration guide](../administration/configuration.md) and
[service administration guide](../administration/services.md).

## Examples and checkout inputs

| File | Purpose |
| --- | --- |
| [smp-server.ini.example](smp-server.ini.example) | Minimal settings fragment to merge into the generated SMP `smp-server.ini`; sets an unprivileged transport example and store-log/report options |
| [file-server.ini.example](file-server.ini.example) | Minimal settings fragment to merge into the generated XFTP `file-server.ini`; sets an unprivileged transport example and memory metadata mode |
| [login.conf.example](login.conf.example) | Optional OpenBSD login class fragments for `smp_server` and `xftp_server` with bounded open-file limits |
| `sources/common.project` | Shared Cabal project settings for both profiles and backends: `tests: False`, `benchmarks: False`, Hackage `index-state: 2026-11-28T00:00:00Z`, system zstd flag, include/library directories and `openbsd80` flag |
| `sources/chat.project`, `sources/mq.project`, `sources/chat.postgresql.project`, `sources/mq.postgresql.project` | Profile and backend project settings concatenated with package lists to produce each prepared `cabal.project.local` |
| `sources/chat.packages`, `sources/mq.packages`, `sources/chat.postgresql.packages`, `sources/mq.postgresql.packages` | Package selection lists for SQLite and PostgreSQL profiles |
| `sources/versions.tsv` | Package revision, upstream versions, toolchain versions, OpenBSD stable release and default source epoch |
| `sources/chat.tsv`, `sources/mq.tsv`, `sources/postgresql.tsv` | Pinned archive and Cabal revision records with destination, SHA-256 and URL |
| `sources/ghc.tsv`, `sources/cabal-install.tsv`, `sources/bootstrap.tsv`, `sources/toolchain.tsv`, `sources/cabal-install.openbsd.json` | Toolchain source, bootstrap and plan inputs |
| `rc.d/smp_server`, `rc.d/xftp_server` | Service scripts installed to `/etc/rc.d`; define daemon user, flags, logger, foreground/background handling and private umask |
| `.github/workflows/toolchain.yml`, `.github/workflows/native-release.yml` | Manual GitHub Actions workflow definitions; see the [continuous integration reference](../development/continuous-integration.md) |

The `.example` files are fragments, not complete configurations. Keep
the generated paths, credentials and required sections of the file
produced by `init` and merge only the reviewed settings. Runtime
archives copy the human documentation, examples and public key under
`/usr/local/share/simplex/docs/`.

## Installed configuration paths

| Path | Created by | Contents |
| --- | --- | --- |
| `/etc/simplex/smp-server/smp-server.ini` | `smp-server init` | SMP relay configuration |
| `/etc/simplex/smp-server/ca.crt`, `server.crt`, `server.key`, `fingerprint` | `smp-server init` | TLS credentials and printed identity fingerprint; private key mode 0600 |
| `/etc/simplex/xftp-server/file-server.ini` | `xftp-server init` | XFTP file-server configuration; filename remains `file-server.ini` even though the installed executable is `xftp-server` |
| `/etc/simplex/xftp-server/ca.crt`, `server.crt`, `server.key`, `fingerprint` | `xftp-server init` | TLS credentials and fingerprint; private key mode 0600 |
| `/etc/simplex/<service>/ca.key` | `init`; move offline after setup and renewals | CA private key; never unveiled to serving processes |
| `/etc/rc.d/smp_server`, `/etc/rc.d/xftp_server` | package install | Service scripts |
| `/etc/login.conf` or an `/etc/login.conf.d/` fragment | Administrator | Optional login class settings; merge or install the example and rebuild the capability database with `cap_mkdb(8)` as described by login.conf(5) |

The parent directories `/etc/simplex` and `/var/simplex` are created by
the administrator as root with mode 0755. Service subdirectories and
state are owned by `_simplexsmp` or `_simplexxftp` with mode 0700; see
the [filesystem layout](filesystem-layout.md).

## Generated defaults and naming

`init` generates TLS credentials using Ed25519 by default because OpenBSD
base LibreSSL does not implement Ed448. On OpenBSD the server invokes
`/usr/bin/openssl`; keep `ca.key` offline and retain `ca.crt`,
`server.crt`, `server.key` and `fingerprint` on the host. The serving
processes never unveil `ca.key` or the configuration directory itself.

SMP initialization uses configuration and state directories and clears
their contents when the INI file is absent. Non-interactive initialization
in the current unreleased snapshot requires `--accept-reports on` or
`--accept-reports off`; the historical `2026-12-27` package predates this
requirement and its shipped manual applies. It generates a queue creation
password unless `--no-password` or `--password` is given and writes transport
ports `5223,443`; remove `443` before an unprivileged start. Review `[TRANSPORT]`, `[STORE_LOG]`,
`[AUTH]`, `[WEB]`, optional `[PROXY]` and `[NAMES]` settings and the
advertised address before first start.

XFTP initialization clears configuration and log directory contents,
including any file store placed inside them, and requires `--path` and
`--quota`. It listens on port `443` by default; select an unprivileged
port such as `8443`. New uploads are allowed without a password by
default; set `create_password` to restrict uploads and `new_files = off`
to stop new uploads while allowing downloads. The store path must stay
stable and separate from logs, web files and configuration. The init
name and log naming retain the upstream `file-server` terminology:
configuration `file-server.ini` and default state log
`file-server-store.log`.

## SMP configuration sections

| Section | Selected keys and purpose |
| --- | --- |
| `[INFORMATION]` | `source_code` for source availability; optional operator, hosting and contact metadata |
| `[TRANSPORT]` | `host` advertised address, `port` listener list (generated `5223,443`), `log_tls_errors` and optional `control_port` |
| `[STORE_LOG]` | `enable`, `store_queues` and `store_messages` (both `memory` or both `database`), `restore_messages`, optional `expire_messages_days`, `log_stats`, `prometheus_interval`, and PostgreSQL `db_connection`, `db_schema`, `db_pool_size`, `db_store_log` |
| `[AUTH]` | `create_password`, `new_queues`, `control_port_admin_password`, `control_port_user_password` and optional `daily_block_queue_quota` |
| `[WEB]` | `accept_reports`, `report_confirmation`, `report_webhook`, `report_webhook_auth`, `admin_password`, `admin_page_token`, `static_path` and optional generated `http`, `https`, `cert` and `key` settings |
| `[PROXY]` | Outbound SOCKS5 and private routing settings including `socks_proxy`, `socks_mode` (default `onion`), `host_mode`, `required_host_mode`, `own_server_domains`, `client_concurrency` and `forward_workers` |
| `[NAMES]` | Optional resolver `enable`, `resolver_endpoint`, `resolver_auth`, `resolver_timeout_ms`, `resolver_max_response_bytes` and `resolver_concurrency` |
| `[INACTIVE_CLIENTS]` | `disconnect`, and `ttl`/`check_interval` when disconnect is on |

SMP PostgreSQL storage requires `pgcrypto` from `postgresql-contrib`.
Migration `20261225_operator_reports` changes report tables and report
log record types; back up before upgrading. Unattended service starts
pass `--confirm-migrations up`, confirming message-store forward migrations
and refusing downgrades; the pinned SMP queue store always applies
queue-schema migrations forward at startup. With memory storage,
enable the store log and `restore_messages = on` to retain undelivered
messages across a clean restart. The legacy journal mode is unsupported.

## XFTP configuration sections

| Section | Selected keys and purpose |
| --- | --- |
| `[INFORMATION]` | `source_code` and optional operator, hosting and contact metadata |
| `[STORE_LOG]` | `enable`, `store_files` (`memory` or `database`), PostgreSQL `db_connection`, `db_schema`, `db_pool_size`, `db_store_log`, `expire_files_hours` (and optional supporter/legend values), `log_stats` and optional `prometheus_interval` |
| `[AUTH]` | `new_files`, `create_password`, `control_port_admin_password` and `control_port_user_password` |
| `[TRANSPORT]` | `host` advertised address, `port` listener port, `log_tls_errors` and optional `control_port` |
| `[FILES]` | `path` for file contents and `storage_quota` (generated by `init --quota`; omit at start to leave quota enforcement disabled) |
| `[INACTIVE_CLIENTS]` | `disconnect`, and `ttl`/`check_interval` when disconnect is on |
| `[WEB]` | `static_path` and optional `http`, `https`, `cert` and `key` settings; `init` does not create `web.crt` or `web.key` |

`store_files = database` requires the PostgreSQL variant and a prepared
schema; SQLite builds support `memory` with optional metadata store log.
File contents remain on disk in the configured store path. Import creates
an absent schema and refuses a nonempty schema with metadata; export
refuses to overwrite a log. The experimental split worker uses
`SIMPLEX_PRIVSEP=1` and validates the store root as described in
[xftp-server](../administration/xftp-server.md) and the
[privilege matrix](../security/privilege-matrix.md).

## Login class example

The login class example defines `smp_server` and `xftp_server` classes
derived from `daemon` with bounded open-file limits. `rc.subr` selects a
login class with the same name when one exists in `/etc/login.conf` or
`/etc/login.conf.d/`, otherwise it uses the `daemon` class. Install the
entries as fragments or merge them into `/etc/login.conf`, then rebuild
the capability database with `cap_mkdb /etc/login.conf` as described by
[login.conf(5)](https://man.openbsd.org/login.conf.5). Check active
classes with `rcctl get smp_server class` and
`rcctl get xftp_server class`, and restart services after changing limits.
Adjust limits for the deployment. The example is optional; the rc.d
scripts do not set a class.
