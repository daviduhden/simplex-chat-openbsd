# OpenBSD sandbox policy

Server confinement is applied after configuration parsing and directory
preparation, before listeners, credentials, stores or web pages are
opened. `Simplex.Messaging.Server.CLI` is the shared policy engine for
SMP and XFTP; it uses typed `System.OpenBSD` bindings behind
`#if defined(openbsd_HOST_OS)` and fails closed on other platforms.
Administrative `init`, `cert`, `delete` and `database` commands run
outside the serving policy and may use `/usr/bin/openssl` through their
normal process environment.

## Validation and ordering

1. Resolve every configured path to a canonical absolute path. Reject
   empty paths, root `/`, control characters, embedded NULs in
   permission strings, `..` components, invalid permissions and any
   path that canonicalizes to `/`.
2. Require every permission character to be from `r`, `w` and `c`.
   `Execute` (`x`) is never granted by server rules.
3. Reject a rule where a writable (`w` or `c`) path equals, contains or is
   contained by a read-only (`r`) path. This prevents a writable log or
   static path from turning configuration, certificate, key, CA,
   PostgreSQL password or TLS trust material into writable files. Two
   writable paths may nest (for example a web static directory under the
   state directory).
4. Merge duplicate canonical paths by unioning permissions and discard
   child rules already covered by a parent directory rule with the same
   permissions.
5. Refuse execution from a set-user-ID or set-group-ID image
   (`issetugid(2)`) before creating directories, starting a worker or
   applying rules. Apply the initial promise set with `unveil`, install
   every rule, lock unveil irreversibly, then reduce to the final serving
   promise set. Any failed native call aborts startup; there is no
   unconfined fallback.

`unveil(2)` attaches permissions to the resolved path/vnode, so rules are
installed using canonical paths rather than retaining an alias spelling.
The earlier claim that a second unveil call cannot increase permissions
was inaccurate; the merge and overlap checks exist to make policy
independent of call order.

## Promise matrix

No confined role requests `exec`, `error`, `proc`, `id`, `getpw`,
`chown`, `dpath`, `fattr` or `flock`. The worker's transient `prot_exec`
is applied only to the freshly executed image for the dynamic loader and
is dropped before the handshake completes.

| Role | Initial promises | Final serving promises | Notes |
| --- | --- | --- | --- |
| SMP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` | Add `unix` for a PostgreSQL Unix socket. |
| XFTP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` | Add `unix` for PostgreSQL Unix socket. |
| XFTP split parent | `stdio rpath wpath cpath inet dns unix recvfd unveil` | `stdio rpath wpath cpath inet dns unix recvfd` | Parent only receives descriptors; it never sends one through IPC. PostgreSQL or other configured paths are added as separate rules. |
| XFTP worker | `stdio rpath wpath cpath unix sendfd unveil prot_exec` (exec ceiling) | `stdio rpath wpath cpath unix sendfd` | Worker only sends descriptors; no `recvfd`, `inet`, `dns`, `exec`, `error` or `proc`. |
| `simplex-chat` | none | none | Interactive client runs under the invoking user; see [architecture](privsep-architecture.md). |

## Path rules

| Role and feature | Read-only paths | Writable paths (`w`/`c`) |
| --- | --- | --- |
| SMP and XFTP services | Exact `cfgPath` files: `smp-server.ini` or `file-server.ini`, `ca.crt`, `server.crt`, `server.key`, `fingerprint`; optional `[WEB] cert`/`key`; resolver/time files `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime`; `/dev/random` and `/dev/urandom` | State/log directory `logPath` (`rwc`), optional web static directory (`rwc`) |
| SMP NAMES resolver or report webhook | Selected trust store when `[NAMES] enable = on` or `[WEB] report_webhook` is configured: nonempty `SSL_CERT_FILE`/`SSL_CERT_DIR`, else nonempty `SYSTEM_CERTIFICATE_PATH`, else `/etc/ssl/cert.pem` | No extra rule |
| XFTP split worker | No extra rule; only its root rule `Read,Write,Create` | Canonical file-store root, owned by the service account with no group, other or set-ID permission bits, no symlink traversal |
| XFTP direct | No extra rule | File-store root as configured |
| PostgreSQL | Configured CA/cert/key/CRL/CRL directory/passfile and `sslrootcert=system` trust paths | Exact Unix socket file (when selected) and explicit `sslkeylogfile` (`rwc`) |

The configuration directory itself is not revealed. Keep `ca.key`,
backups and unrelated files outside the serving account's visible paths.
Paths must be absolute (or resolved relative to the current directory at
startup); parent directories must be trusted because validation and
creation are separate operations. `WEB` paths are revealed only as
configured; keep web listeners disabled unless needed.

## PostgreSQL parsing

The sandbox parser accepts URI and keyword libpq connection formats,
quoted values, backslash escapes and percent decoding. It rejects
`service`/`PGSERVICE`, invalid or out-of-range decimal ports, Unix socket
hosts containing control characters or `.`/`..` components, and
unconfigured service files. A Unix socket rule targets
`.s.PGSQL.PORT` under the selected absolute directory. TCP uses the
normal network promises. Service accounts should specify an explicit
database user and explicit passfile/TLS paths; home-relative implicit
libpq defaults are intentionally not unveiled and fail closed. See
[services](services.md#postgresql-storage) for role and file setup.

## SMP listener note

The current TCP listener selects one resolved address family and prefers
IPv4 on OpenBSD because the system does not accept IPv4-mapped connections
on IPv6 sockets. Operators must advertise and firewall the selected
family; dual-family binding requires a separate listener lifecycle change
and is listed as pending native work in the validation guide.

## Verification

The installed lifecycle test checks the exact process promise flags,
UID, routing domain, table and `p/U` state flags, worker count, split
upload/download, malformed worker protocol rejection and orderly
shutdown. Process flags cannot enumerate the actual unveiled path set;
use native tracing and negative path probes on an isolated OpenBSD guest
to verify the effective policy.
