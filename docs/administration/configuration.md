# Configuration reference

SMP reads `/etc/simplex/smp-server/smp-server.ini` and XFTP reads
`/etc/simplex/xftp-server/file-server.ini`. Both are INI files with
case-sensitive section and key names. Keep generated paths, credentials and
`[INFORMATION]` fields from `init`; merge the
[SMP example](../reference/smp-server.ini.example) or
[XFTP example](../reference/file-server.ini.example) instead of replacing the
whole file. Use `man 1 smp-server` and `man 1 xftp-server` for commands;
[services](services.md) covers accounts, PostgreSQL and certificates,
[storage](storage.md) covers backends and migrations, and
[backup and restore](backup-and-restore.md) covers recovery.

Startup rejects missing required keys, invalid `on`/`off` values, malformed
numbers parsed by strict readers, invalid URLs or credentials, unsafe sandbox
paths and invalid database connection settings. A malformed
`prometheus_interval` or `[WEB] http`/`https` value is silently ignored rather
than rejected. Administrative commands (`init`, `cert`, `delete`, `database`)
do not apply the serving sandbox.

## Common behavior

### Information section

Both servers use `[INFORMATION]`. If `source_code` is absent, startup warns
that server source code is not specified and the other information fields are
not published. Initialization with any other information option requires
`--source-code`.

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `source_code` | generated upstream URL; commented placeholder in `init` | Required for any other field to be used; interactive init accepts empty default or requires `http://` or `https://` URI |
| `usage_conditions` | unset | URI or text; optional `condition_amendments` companion |
| `condition_amendments` | unset | Published with `usage_conditions` when present |
| `server_country` | unset | Exactly two ASCII letters, upper-cased (ISO 3166-1 alpha-2) |
| `operator` | unset | Entity name; optional `operator_country` |
| `operator_country` | unset | Two ASCII letters, requires `operator`; with `--yes`, flags reject it without `operator` |
| `website` | unset | Operator website string |
| `admin_simplex`, `admin_email`, `admin_pgp`, `admin_pgp_fingerprint` | unset | Administrative contacts; SimpleX address parsed as a contact link; PGP URI and fingerprint published together |
| `complaints_simplex`, `complaints_email`, `complaints_pgp`, `complaints_pgp_fingerprint` | unset | Complaint contacts; same parsing as admin contacts |
| `hosting` | unset | Hosting entity name; optional `hosting_country` |
| `hosting_country` | unset | Two ASCII letters, requires `hosting`; with `--yes`, flags reject it without `hosting` |
| `hosting_type` | unset; generated `virtual` | `virtual`, `dedicated`, `colocation` or `owned`; invalid value aborts startup |

### Host and listener ports

`[TRANSPORT] host` is print and advertisement information only. It is used in
the printed server address and generated site; it does not restrict bind
interfaces, and changing it later does not change the certificate common name
chosen at initialization. Binding uses the configured port(s), regardless of
whether the host is a public name, private address or onion name. Choose ports
you can expose and configure firewall and DNS separately.

The pinned MQ TCP listener binds a wildcard address on one family only and
prefers IPv4 when both families resolve. On an ordinary dual-stack host it
listens on IPv4 only; there is no option to request IPv6 or dual-stack
binding. Check actual sockets with `netstat` and publish only bound addresses.
The packaged services run unprivileged, so port
443 requires explicit privileged redirection or a different port such as 5223
for SMP and 8443 for XFTP.

### TLS trust-store selection

The optional SMP `[NAMES]` resolver client and configured SMP
`[WEB] report_webhook` client use this trust-store selection. An unset or
empty variable is treated as absent:

1. Nonempty `SSL_CERT_FILE` and nonempty colon-separated entries in
   `SSL_CERT_DIR` take precedence. Both may contribute paths.
2. Otherwise nonempty `SYSTEM_CERTIFICATE_PATH` selects that path.
3. Otherwise `/etc/ssl/cert.pem` is used.

The SMP sandbox unveils only the selected path(s), and only when `NAMES` is
enabled or `report_webhook` is configured. Without either feature no CA
trust-store rule is added. For PostgreSQL connections,
`sslrootcert=system` unveils `/etc/ssl/cert.pem` plus nonempty
`SSL_CERT_FILE` and `SSL_CERT_DIR` entries; an explicit `sslrootcert` path
unveils only that file. Keep custom trust files readable by the service
account and in a trusted parent directory.

## SMP server keys

### `[STORE_LOG]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `enable` | off | `on` or `off`; enables the queue store log when using memory storage |
| `store_queues` | `memory` | `memory` or `database`; `journal` is removed and rejected |
| `store_messages` | `memory` | `memory` or `database`; must equal `store_queues`; database only in the PostgreSQL variant |
| `db_connection` | `postgresql://smp@/smp_server_store` | libpq URI or keyword connection string for database storage; service files are rejected by the sandbox |
| `db_schema` | `smp_server` | Schema name for database storage |
| `db_pool_size` | `10` | Integer connection pool size |
| `db_store_log` | `off` | `on` or `off`; writes database changes to `smp-server-store.log` and requires both schema and log file to exist at startup |
| `db_deleted_ttl` | `1814400` seconds (21 days) | Parsed directly as seconds when present despite generated comment wording; integer |
| `restore_messages` | follows `enable` when absent | `on` or `off`; saves and restores undelivered messages and notification state for memory storage |
| `expire_messages_days` | `21` | Integer days; message expiration TTL |
| `expire_messages_on_start` | `on` when absent; generated `on` | `on` or `off`; expire old messages at startup |
| `expire_messages_on_send` | `on` when absent; generated `off` | `on` or `off`; expire old messages when sending |
| `expire_ntfs_hours` | `24` | Integer hours; notification expiration TTL |
| `log_stats` | `off` | `on` or `off`; writes daily CSV statistics to `smp-server-stats.daily.log` |
| `prometheus_interval` | unset | Integer seconds; when present writes `smp-server-metrics.txt` at that interval |

### `[AUTH]`

`create_password`, `control_port_admin_password` and
`control_port_user_password` use the shared basic-auth character rule:
printable ASCII without whitespace, `@`, `:` or `/`. Passwords in the server
address can expose credentials in arguments and logs.

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `new_queues` | `on` | `on` or `off`; allow creating new queues |
| `create_password` | unset | Optional password required for new queues; embedded in server address |
| `control_port_admin_password` | unset | Optional admin password for control port; same character rule |
| `control_port_user_password` | unset | Optional user password for control port; same character rule |
| `daily_block_queue_quota` | `20` | Integer limit for blocking queues via control port/admin per UTC day; `0` disables limit, `-1` prohibits blocking |

### `[TRANSPORT]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `host` | missing prints `<hostnames>` | Print/advertise only; not a bind restriction |
| `port` | required; generated `5223,443` | Required comma-separated TLS ports; use e.g. `5223` for unprivileged start |
| `log_tls_errors` | `off` | `on` or `off` |
| `auth_error_delay_ms` | `50` | Integer milliseconds minimum AUTH error delay |
| `websockets` | required; generated `off` | `off`, `on` (port 80), or comma-separated WebSocket ports excluding TLS ports; deprecated/testing only |
| `control_port` | unset; generated commented `5224` | Optional control port number; keep disabled unless configured and required |

### `[PROXY]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `socks_proxy` | unset; generated commented `localhost:9050` | Optional SOCKS5 endpoint with optional auth for forwarding to destination servers |
| `socks_mode` | `onion` | `onion` (only onion-only destinations) or `always` (all destinations); invalid value aborts |
| `host_mode` | `public` | `public` or `onion`; preferred destination host type; invalid value aborts |
| `required_host_mode` | `off` | `on` or `off`; refuse connections without preferred host type |
| `own_server_domains` | empty | Space-separated domain suffixes you operate, used for proxy statistics |
| `client_concurrency` | `500` | Integer per-client concurrency limit for proxy commands and name resolution |
| `forward_workers` | `8` | Integer workers forwarding messages in queue order |

Initialization flags `--socks-proxy` and `--own-domains` write the
corresponding keys. You may need a separate SOCKS proxy instance for incoming
single-hop requests. The server also acts as an SMP proxy for forwarding;
`required_host_mode` enforces the preferred destination host type for those
outbound connections.

### `[NAMES]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `enable` | `off` | `on` or `off`; enables public-name resolution |
| `resolver_endpoint` | required when enabled | Absolute `http` or `https` URL with a host and no userinfo |
| `resolver_auth` | unset | `basic <user>:<password>` or `bearer <token>`; required syntax when present; plain HTTP with auth only for exact hosts `0.0.0.0`, `localhost`, `127.0.0.1`, `[::1]` |
| `resolver_timeout_ms` | `3000` | Integer milliseconds in range 100-60000 |
| `resolver_max_response_bytes` | `16000` | Integer bytes in range 1024-16000 |
| `resolver_concurrency` | `5000` | Integer maximum concurrent forwarded name resolutions per proxy connection |

Startup probes the endpoint and logs failure without exiting; resolution
requests fail until it is reachable. The same URL and auth validation applies
to `[WEB] report_webhook`.

### `[INACTIVE_CLIENTS]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `disconnect` | `off` when absent; generated `on` | `on` or `off`; enables inactive client expiration |
| `ttl` | required when `disconnect = on`; generated `21600` | Integer seconds of inactivity |
| `check_interval` | required when `disconnect = on`; generated `3600` | Integer seconds between checks |

### `[WEB]`

The following report controls describe the current unreleased snapshot. The
2026-12-27 package predates report opt-in, admin pages and webhooks.

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `static_path` | unset (generated `logPath/www`) | Writable directory for generated informational site; keep separate from config, keys and trust paths |
| `http` | unset | Optional embedded plain HTTP port integer |
| `https` | unset; generated `443` unless `--disable-web` | Optional embedded HTTPS port integer; set with `cert` and `key` |
| `cert`, `key` | generated paths `cfgPath/web.crt`, `cfgPath/web.key` | Read-only TLS certificate and key files for embedded HTTPS; `init` writes the paths but does not create these files |
| `accept_reports` | `on` when absent | `on` or `off`; `off` hides reporting and refuses new reports while keeping stored reports |
| `report_confirmation` | `Thank you for your report.` | Text shown after report submission; empty falls back to default |
| `admin_password` | unset | Optional admin page password, at least 16 characters |
| `admin_page_token` | unset | Optional `/admin?token=...` token, at least 16 characters, only letters, digits, `-` and `_` |
| `report_webhook` | unset | Optional absolute `http` or `https` JSON POST endpoint with host and no userinfo |
| `report_webhook_auth` | unset | `basic <user>:<password>` or `bearer <token>`; rejected without `report_webhook`; plain HTTP with auth only for exact hosts `0.0.0.0`, `localhost`, `127.0.0.1`, `[::1]` |

Both configured HTTP and HTTPS webhooks initialize the TLS client trust store.
The webhook retries with a 5-second initial interval, maximum interval 10
minutes and 10-second request timeout. With the control port enabled, the user
role can send `reports on` or `reports off` until restart. Admin access uses
`admin_password` or `admin_page_token`. Keep admin credentials out of logs and
the example file. `init` writes the `cert` and `key` paths but does not create
`web.crt` or `web.key`; provision a certificate and key before enabling
embedded HTTPS, or use `init --disable-web` and keep those settings disabled.

## XFTP server keys

`[INFORMATION]` and listener behavior match the common sections above. XFTP
has no `[PROXY]` or `[NAMES]` section.

### `[STORE_LOG]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `enable` | off | `on` or `off`; enables `file-server-store.log` for memory metadata |
| `store_files` | `memory` | `memory` or `database`; database only in the PostgreSQL variant |
| `db_connection` | `postgresql://xftp@/xftp_server_store` | libpq URI or keyword connection string for database metadata |
| `db_schema` | `xftp_server` | Schema name for database metadata |
| `db_pool_size` | `10` | Integer connection pool size |
| `db_store_log` | `off` | `on` or `off`; writes database changes to `file-server-store.log`; with off, an existing store log conflicts with database mode |
| `expire_files_hours` | `48` | Integer hours; applies to newly created files only |
| `expire_files_hours_for_supporter` | unset | Integer hours for supporter entitlement; must not be below `expire_files_hours` |
| `expire_files_hours_for_legend` | unset | Integer hours for legend entitlement; must not be below `expire_files_hours` |
| `log_stats` | `off` | `on` or `off`; writes daily CSV statistics to `file-server-stats.daily.log` |
| `prometheus_interval` | unset | Integer seconds; when present writes `xftp-server-metrics.txt` at that interval |

XFTP file contents always remain on disk under `[FILES] path`, including in
PostgreSQL metadata mode. The importer creates an absent schema and applies
forward migrations, and rejects a target whose `files` table already contains
rows; see [storage](storage.md).

### `[AUTH]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `new_files` | `on` | `on` or `off`; `off` refuses new uploads while allowing downloads |
| `create_password` | unset | Optional password required for new uploads; printable ASCII without whitespace, `@`, `:` or `/` |
| `control_port_admin_password` | unset | Optional control port admin password; same character rule |
| `control_port_user_password` | unset | Optional control port user password; same character rule |

### `[TRANSPORT]` and `[FILES]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `host` | missing prints `<hostnames>` | Print/advertise only; not a bind restriction |
| `port` | required; generated `443` | Required single XFTP TLS port; replace with an unprivileged port before start |
| `log_tls_errors` | `off` | `on` or `off` |
| `control_port` | unset; generated commented `5226` | Optional control port number |
| `path` | required (`init --path`) | Writable file-store directory; must not overlap configuration, state, web or database paths |
| `storage_quota` | generated by required `init --quota`; optional at `start` | Parsed file size such as `100gb`. If omitted from an existing INI at startup, quota enforcement is disabled (effectively unlimited), so set an explicit value below available capacity. |

In the experimental `SIMPLEX_PRIVSEP=1` mode, `path` must also be absolute,
canonical and owned by the service account with no group, other or set-ID bits
(`0700` recommended), with no symlink traversal or overlap. The default service
does not set `SIMPLEX_PRIVSEP`; ensure it is unset or `0` for direct storage.

### `[INACTIVE_CLIENTS]`

Same keys and defaults as SMP: `disconnect` (`off` when absent; generated
`off`), and `ttl`/`check_interval` required when enabled (defaults reflected
as `21600` and `3600`).

### `[WEB]`

| Key | Default | Constraints and meaning |
| --- | --- | --- |
| `static_path` | unset (generated `logPath/www`) | Writable directory for generated informational site |
| `http` | unset | Optional embedded plain HTTP port integer |
| `https` | unset | Optional embedded HTTPS port integer; set with `cert` and `key` |
| `cert`, `key` | generated commented paths `cfgPath/web.crt`, `cfgPath/web.key` | Read-only web certificate and key for embedded HTTPS; `init` does not create these files |

## Sandbox path implications

The serving `start` paths unveil only exact files and directories needed by
the configured features:

- Configuration directory itself is not unveiled; only `smp-server.ini` or
  `file-server.ini`, `ca.crt`, `server.crt`, `server.key` and `fingerprint`
  are read-only. `ca.key` is not needed during serving.
- The state/log directory (`/var/simplex/smp-server` or
  `/var/simplex/xftp-server`) is writable, along with `WEB static_path` and
  the configured web files. Keep these separate from configuration and keys.
- XFTP direct storage adds a writable rule for `[FILES] path`; split mode
  withholds that rule from the network process and gives it only to the
  worker.
- PostgreSQL database mode adds a `unix` promise and write access to the exact
  `.s.PGSQL.PORT` socket file when a Unix socket is used, plus only explicitly
  configured TLS, certificate, revocation and password file paths. Service
  files (`service`/`PGSERVICE`) are rejected. Avoid `sslkeylogfile` in
  production.
- `[NAMES]` or `report_webhook` adds the selected trust-store read rule
  described above. No implicit home-relative libpq defaults are unveiled.

Empty paths, root path rules, `..` components, control characters, invalid
permissions, canonicalization failures, set-ID execution and writable/read-only
overlap are rejected. Directory creation can precede a later overlap rejection;
keep trusted parent directories and keep writable storage apart from read-only
configuration and credentials. See [sandboxing](../security/sandboxing.md) and
[privilege separation](../architecture/privilege-separation.md).

## Related configuration files

- [SMP example](../reference/smp-server.ini.example)
- [XFTP example](../reference/file-server.ini.example)
- [login.conf example](../reference/login.conf.example)
- [SMP server guide](smp-server.md)
- [XFTP server guide](xftp-server.md)
- [Troubleshooting](troubleshooting.md)
