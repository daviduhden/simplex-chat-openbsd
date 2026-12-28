# Troubleshooting

Diagnose with the affected version, its build record and the service logs.
Keep pledge, unveil and privilege separation enabled while investigating;
never bypass verification or weaken confinement to make a service start. Run
`man 1 simplex-chat`, `man 1 smp-server` or `man 1 xftp-server` for the exact
installed options, and see [services](services.md) for account and PostgreSQL
setup, [configuration](configuration.md) for INI keys and
[storage](storage.md) for migrations.

## Package, dependencies and ABI

| Symptom | Checks |
| --- | --- |
| `pkg_add` reports a missing shared library or `@wantlib` mismatch | Compare `uname -r`, `sysctl -n kern.version`, `machine` and the `.BUILDINFO` for the package. Stable and current share a release number but differ in library ABI. Install dependencies from the matching official repository. Do not force `-D unsigned` or incompatible libraries. |
| Program starts then fails with a loader error | Run `ldd /usr/local/bin/simplex-chat` (and `smp-server`, `xftp-server`), `pkg_info -f` and `pkg_info -L simplex-openbsd`. Check `pkg_add -n` dry-run results and configured `PKG_PATH` or mirror. |
| Package replacement reports path conflicts | The `sqlite` and `postgresql` variants own the same paths. Remove the other variant or use the matching replacement package; do not install both. |
| Running a manual installer changed the binary | Remove the upstream-installed binary from `PATH`; use the OpenBSD package and `pkg_add -r` for updates. |

## Chat profiles, keys and migrations

| Symptom | Checks |
| --- | --- |
| `Database file is invalid or encrypted` or prompt for a key | The SQLite profile is encrypted with a missing or wrong key. Enter the key at the hidden prompt or pass `-k`/`--key`; the key must match on every run. Confirm you opened the intended `-d` prefix; a different prefix starts an empty profile. Restore both `.db` files and the key together if needed. |
| Wrong profile or missing contacts | Check the `-d` path and that both `<prefix>_chat.db` and `<prefix>_agent.db` are present. Do not reinitialize over existing files. |
| Migration prompt or `app has newer version` error | Back up both SQLite files or the PostgreSQL database first. `--yes-migrate` confirms forward migrations only; downgrades are not confirmed by it. An older binary may not read a newer schema; restore the matching older package, configuration and state together. |
| SQLite migration failed midway | Stop Chat and inspect the `.bak` files and disk space. The automatic backup is overwritten by later migrations; restore a verified offline copy rather than assuming `.bak` is current. |
| Temporary file or rename errors when transferring files | Set `--temp-folder` to a private directory on the same filesystem as the download destination, and check `df -h` and `df -i`. Set `--files-folder` for attachments. Keep files and directories writable by your user only. |
| `VACUUM` needs space or fails | SQLite migrations vacuum using file-backed temporary storage. Free space in the database filesystem or temporary location, or rerun with `--disable-vacuum` after taking a verified backup. |
| PostgreSQL profile startup fails | Test the exact connection as your user, check `pgcrypto`, schema prefix and ownership, `--create-schema` use, and avoid passwords in `-d` (Chat prints the connection string at startup). Check `--schema-prefix` produces the expected pair of schemas. |
| Encrypted profile key lost | The SQLCipher key is not recoverable from the database. Restore both database files together with the recorded key; changing keys requires a closed backup first. |

## SMP and XFTP startup

| Symptom | Checks |
| --- | --- |
| Service exits immediately | Check `doas rcctl check`, `daemon.info` syslog and a foreground `start` as the service user with the service stopped. Check config ownership, config path, certificate files, fingerprint, listener conflicts and writable state/store directories. |
| Startup fails on port 443 or permission denied | The generated SMP config lists `5223,443` and XFTP lists `443`; replace privileged ports with unprivileged ports such as 5223 and 8443, or arrange explicit redirection separately. Check `netstat -an -p tcp`. |
| Database mode refuses to start because a store log or journal exists | In database storage mode, active store logs or a legacy `messages` journal directory conflict with database storage when log storage is off; move or preserve them with a backup. Check `db_store_log` rules in [configuration](configuration.md). |
| Database mode refuses to start with `db_store_log = on` | SMP requires the target schema and `smp-server-store.log` to exist when `db_store_log` is on. Confirm the schema name and log path, or leave `db_store_log = off`. |
| Message restore creates a `.bak` file | This is normal: restored message, notification and counter files are renamed `.bak`. Do not delete the active store log. |
| `store_messages = journal` rejected | The legacy journal mode is removed. Export with an older supported binary if needed, then use memory with `restore_messages` or PostgreSQL migration. |

## PostgreSQL authentication, extensions and migrations

| Symptom | Checks |
| --- | --- |
| Authentication fails | Test the exact libpq connection as the service user with `psql -X -w`. Verify socket directory/port, `pg_hba.conf`, role, database and schema ownership. Check passfile owner matches the service account, mode is 0600, and the line has the correct host, port, database, role and escaped password. |
| Startup rejects `PGSERVICE` or a PostgreSQL service file | The server sandbox rejects service files because they reference undisclosed paths. Put the connection keyword string or URI directly in `db_connection` and specify explicit TLS/password paths. |
| `function public.digest(...) does not exist` | Install `postgresql-contrib` and run `CREATE EXTENSION pgcrypto WITH SCHEMA public;` in the SMP database or Chat database as an administrator. XFTP metadata does not need `pgcrypto`. |
| Fresh database startup says schema does not exist | Fresh startup requires the configured schema already exists (for example `smp_server` or `xftp_server`) and is owned by the role. Create it as shown in [services](services.md). Combined SMP import and XFTP import create an absent schema themselves under their documented conditions. |
| SMP `database import` targets the wrong database or schema | The SMP database CLI ignores INI `db_connection`, `db_schema` and `db_pool_size` and uses its own `--database`, `--schema`, `--pool-size` and `--table` options. Pass the target explicitly. XFTP database commands use the INI configuration instead. |
| Import says schema already exists or log exists | Preserve both logs and the schema, stop the service, and back up before retrying. SMP combined import requires an absent schema and both logs; XFTP import refuses a target whose `files` table already has rows. Investigate partial imports instead of deleting evidence. |
| Migration conflict, newer database than app, or downgrade refusal | Stop the service and back up databases and state. The service scripts pass `--confirm-migrations up` and refuse downgrades; in the pinned SMP code, queue-schema migrations always apply forward at startup and cannot be downgraded by the flag. Do not attempt an untested manual downgrade; restore the matching old package, configuration, database dump and store logs together. See [storage](storage.md) and [upgrading](../getting-started/upgrading.md). |
| XFTP metadata restored but files cannot be downloaded | File contents are not in PostgreSQL or the metadata log. Restore the matching file store at the configured absolute path and verify quota, expiration and ownership. |

## Login classes and resource limits

| Symptom | Checks |
| --- | --- |
| `rcctl get smp_server class` reports `daemon` instead of `smp_server` | The login class is missing or not visible to `getcap`. Add a class named exactly `smp_server` (or `xftp_server`) in `/etc/login.conf` or `/etc/login.conf.d/<service>`, rebuilding with `cap_mkdb(8)` when editing `/etc/login.conf` as described in `login.conf(5)`, and restart. There is no `rcctl set ... class` selection step; the class name matches the service script. |
| Too many open files or descriptor exhaustion | Inspect process limits, open descriptors and connection load; raise `openfiles-cur`/`openfiles-max` in the matching class, rebuild with `cap_mkdb`, and restart. Keep room for temporary files, backups and database recovery. |
| Memory or thread pressure under load | Check memory, `df -h`, `df -i`, process state and concurrency settings such as SMP proxy workers or Chat pool size. Adjust limits deliberately and retest; the server sandbox does not reserve resources. |

## Listeners, IPv4 and IPv6

| Symptom | Checks |
| --- | --- |
| Clients cannot connect after changing `host` | `[TRANSPORT] host` is print/advertise only and does not bind interfaces. Check `[TRANSPORT] port` and any `[WEB]` ports, firewall rules and actual sockets with `netstat -an -f inet -p tcp` and `netstat -an -f inet6 -p tcp`. |
| Only one address family listens on a wildcard | The pinned listener selects one wildcard address and prefers IPv4 when both families resolve. Ordinary dual-stack hosts listen on IPv4 only; there is no option to force IPv6 or bind both families. Publish only verified A/AAAA records for addresses actually bound. |
| Certificate name does not match client connection | Verify the client address uses the certificate common name/fingerprint from initialization or renewal. The certificate does not restrict bind addresses. |
| Static site or web listener conflict | Check `[WEB] http`, `https`, `cert`, `key` and `static_path`. For SMP, `websockets = on` uses port 80 and `websockets = 443` style values are deprecated testing settings; remove `443` from `[TRANSPORT] port` unless intentionally serving it. |

## Tor, SOCKS5 and resolution

| Symptom | Checks |
| --- | --- |
| Chat cannot reach relays through Tor | Confirm Tor's SOCKS5 listener on `127.0.0.1:9050` and run `simplex-chat -x` or specify `--socks-proxy=127.0.0.1:PORT`. Check `/network` or the startup line for the active proxy and mode. |
| Proxy used for the wrong destinations | Chat defaults to `--socks-mode always`; use `--socks-mode onion` for onion-only proxying and `--host-mode` with `public` or `onion` plus `--required-host-mode` to enforce preferred host types. Changing SOCKS alone does not prove all application traffic uses Tor. |
| SMP server cannot forward to an onion-only or destination server | Check `[PROXY] socks_proxy`, `socks_mode` (default `onion`; `always` for all destinations), `host_mode` (default `public`), `required_host_mode`, and whether the SOCKS listener is reachable. Check daemon logs for proxy connection errors. |
| Name resolution requests fail | Confirm `[NAMES] enable = on`, absolute `resolver_endpoint`, valid `resolver_auth` syntax and reachability. Startup only logs a failed probe; requests fail until the endpoint works. Plain HTTP with auth is accepted only for the exact hosts `0.0.0.0`, `localhost`, `127.0.0.1` and `[::1]`. |

## Reports, admin access and webhooks

The report opt-in, admin page and webhook settings belong to the current
unreleased snapshot; the 2026-12-27 package predates them. Check the shipped
manual for the exact installed version.

| Symptom | Checks |
| --- | --- |
| Reports are accepted although you expected them disabled | If `[WEB] accept_reports` is absent, reports default to accepted. Set `accept_reports = off` and restart; non-interactive `init` requires explicit `--accept-reports` with `on` or `off`. The control port user role can toggle `reports on` or `reports off` until restart. |
| Admin page or token rejected | `admin_password` and `admin_page_token` must each be at least 16 characters, and the token may contain only letters, digits, `-` and `_`. Check the exact value and restart after changes. |
| Webhook configuration aborts startup | `report_webhook_auth` without `report_webhook` is rejected. URLs must be absolute `http`/`https` with a host and no userinfo. Plain HTTP with auth is accepted only for exact hosts `0.0.0.0`, `localhost`, `127.0.0.1` and `[::1]`; use HTTPS for remote destinations. |
| Webhook delivery fails | Check outbound DNS/TCP/TLS, the endpoint response and daemon logs; retries use bounded backoff (initial 5 seconds, maximum 10 minutes, 10-second request timeout). Verify selected CA trust store with `SSL_CERT_FILE`/`SSL_CERT_DIR` over `SYSTEM_CERTIFICATE_PATH` over `/etc/ssl/cert.pem`; the sandbox unveils the selected path(s). Test the same trust store manually as the service user. |

## XFTP quota, symlinks and the experimental worker

| Symptom | Checks |
| --- | --- |
| Uploads fail or quota warning appears | Compare `[FILES] storage_quota` with used storage (`df -h`, directory contents). A quota below used storage prevents uploads. Check `expire_files_hours`, entitlement limits (must not be below `expire_files_hours`), free inodes and file ownership. Quota changes apply to new accounting and do not delete files. |
| Store path or symlink rejection | `[FILES] path` must be a real dedicated directory, writable by `_simplexxftp` and not overlapping config, log, web or database paths. In experimental split mode it must be absolute, canonical, free of symlink traversal and owned with no group/other/set-ID bits (`0700` recommended). Verify with `realpath`, `stat -f '%Su:%Sg %Lp %N'` and inspect parent directories. |
| `SIMPLEX_PRIVSEP` rejection or fallback concerns | The default service leaves the variable unset or `0`; only unset, empty, `0` or `1` are accepted. `1` enables the experimental worker and never falls back to direct access. A failed or dead worker makes file operations fail closed until restart. Stop the service, fix ownership/mode/path overlap, and restart with the intended setting. |
| Worker starts but file operations fail | Check daemon logs for IPC, frame or worker errors, confirm both processes run as `_simplexxftp`, and verify the store root and existing store log use the same path. Restart the service to spawn a fresh worker. Native validation of failure and worker-death paths remains tracked in the release evidence. |

## Sandbox path errors

Startup validates paths before locking unveil. Typical rejections are:

- Empty path or empty permission rule; invalid permission character (only
  `r`, `w` and `c` are accepted); NUL or control characters in a path.
- Parent components (`..`), root path rules, canonicalization failure, or a
  writable path equal to, containing or contained by a read-only path.
- Set-user-ID or set-group-ID execution of the server image.
- PostgreSQL service files, nonnumeric or out-of-range ports, or Unix socket
  hosts containing control characters or `.`/`..` components.
- Missing or unsafe file-store ownership/mode/symlink checks in experimental
  XFTP split mode.

Keep exact configuration and credential files, writable state, static web
files, file store, PostgreSQL socket and explicit TLS/password files in
separate trusted directories. The configuration directory itself is not
unveiled, and implicit home-relative libpq files are not released. Directory
creation can happen before a later overlap rejection, so check parent
permissions and path overlap before starting. Administrative commands (`init`,
`cert`, `delete`, `database`) run outside this policy.

## Related guides

- [Services](services.md)
- [Configuration](configuration.md)
- [Storage](storage.md)
- [Backup and restore](backup-and-restore.md)
- [SMP server](smp-server.md) and [XFTP server](xftp-server.md)
- [Chat guide](simplex-chat.md)
- [Sandboxing](../security/sandboxing.md) and
  [privilege separation](../architecture/privilege-separation.md)
