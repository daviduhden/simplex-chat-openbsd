# Sandboxing

Server confinement is applied after configuration parsing and directory
preparation, before listeners, credentials, stores or web pages are
opened. `Simplex.Messaging.Server.CLI` is the shared policy engine for
SMP and XFTP; it uses typed `System.OpenBSD` bindings behind
`#if defined(openbsd_HOST_OS)` and fails closed on other platforms.
Administrative `init`, `cert`, `delete` and `database` commands run
outside the serving policy and may use `/usr/bin/openssl` through their
normal process environment. Chat has no server sandbox.

See the dedicated [pledge policy](pledge.md),
[unveil policy](unveil.md), [privilege matrix](privilege-matrix.md) and
[architecture view](../architecture/privilege-separation.md).

## Startup decision flow

```mermaid
flowchart TD
    A["Read INI and select storage mode"] --> B["Reject set-ID image and validate rule syntax"]
    B --> C{"XFTP with SIMPLEX_PRIVSEP=1?"}
    C -->|"yes"| D["Check canonical store root and isolation"]
    C -->|"no"| E["Create configured writable directories"]
    D --> E
    E --> F["Resolve canonical paths; reject writable/read-only overlap"]
    F --> G{"XFTP split selected?"}
    G -->|"yes"| H["Recheck store isolation and start fresh worker"]
    G -->|"no"| I["Pledge initial set with unveil"]
    H --> I
    I --> J["Install exact unveil rules and lock unveil"]
    J --> K["Reduce to final serving promises"]
    K --> L["Open listeners, credentials, stores and pages"]
    B -.->|"invalid syntax or set-ID"| X["Abort startup; no unconfined fallback"]
    F -.->|"invalid path or overlap"| X
    H -.->|"store root or spawn failure"| X
    I -.->|"failed native call"| X
    J -.->|"failed native call"| X
    K -.->|"failed native call"| X
```

The worker image follows its own dispatch: it validates fd 3 and the
store root, locks one unveil rule and reduces to its final promises
before serving. See
[privilege-separation architecture](../architecture/privilege-separation.md).

## Validation and ordering

1. Resolve every configured path to a canonical absolute path. Reject
   empty paths, root `/`, control characters, embedded NULs in
   permission strings, `..` components, invalid permissions and any path
   that canonicalizes to `/`.
2. Require every permission character to be from `r`, `w` and `c`.
   Execute (`x`) is never granted by server rules.
3. Reject a rule where a writable (`w` or `c`) path equals, contains or
   is contained by a read-only (`r`) path. This prevents a writable log
   or static path from turning configuration, certificate, key, CA,
   PostgreSQL password or TLS trust material into writable files. Two
   writable paths may nest, for example a web static directory under the
   state directory.
4. Merge duplicate canonical paths by unioning permissions and discard
   child rules already covered by a parent directory rule with the same
   permissions. Because a later unveil call for an existing path can
   replace permissions, these checks make policy independent of call
   order.
5. Refuse execution from a set-user-ID or set-group-ID image
   (`issetugid(2)`) before creating directories, starting a worker or
   applying rules. Rule syntax and path form are validated before server
   directories are created; only `rwc` server rules may create
   directories, never database file rules.
6. After directory creation, resolve every path again and run the full
   writable/read-only overlap validation before applying and locking
   unveil rules. Directory creation can therefore precede a later overlap
   rejection. Set-ID rejection also runs again before sandboxing.
7. Apply the initial promise set with `unveil`, install every rule, lock
   unveil irreversibly, then reduce to the final serving promise set. Any
   failed native call aborts startup; there is no unconfined fallback.

Parent directories must be trusted because checking a path and creating
it are separate operations. The configuration directory itself is not
revealed. See the [unveil policy](unveil.md) for the complete path rules
and trust-store precedence.

## Promise summary

| Role | Initial promises | Final serving promises |
| --- | --- | --- |
| SMP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP split parent | `stdio rpath wpath cpath inet dns unix recvfd unveil` | `stdio rpath wpath cpath inet dns unix recvfd` |
| XFTP worker | `stdio rpath wpath cpath unix sendfd unveil prot_exec` (exec ceiling) | `stdio rpath wpath cpath unix sendfd` |
| `simplex-chat` | none | none |

Add `unix` to both columns for SMP or direct XFTP with a PostgreSQL Unix
socket. The split parent only receives descriptors and never sends one;
the worker only sends descriptors and has no `recvfd`, `inet`, `dns`,
`exec`, `error` or `proc`. No confined role requests `exec`, `error`,
`proc`, `id`, `getpw`, `chown`, `dpath`, `fattr` or `flock`. The worker
uses transient `prot_exec` only for the freshly executed image's dynamic
loader and drops it before the handshake completes. See
[pledge policy](pledge.md) for rules and rationale.

## Path model

The service rules are exact-file, read/write/create rules. The table
summarizes the main categories; the complete precedence and PostgreSQL
rules are in [unveil policy](unveil.md).

| Role and feature | Read-only paths | Writable paths (`w`/`c`) |
| --- | --- | --- |
| SMP and XFTP services | Exact `cfgPath` files: `smp-server.ini` or `file-server.ini`, `ca.crt`, `server.crt`, `server.key`, `fingerprint`; optional `[WEB] cert`/`key`; `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime`; `/dev/random` and `/dev/urandom` | State/log directory `logPath` (`rwc`), optional web static directory (`rwc`) |
| SMP NAMES resolver or report webhook | Selected trust store when `[NAMES] enable = on` or `[WEB] report_webhook` is configured: nonempty `SSL_CERT_FILE`/`SSL_CERT_DIR`, else nonempty `SYSTEM_CERTIFICATE_PATH`, else `/etc/ssl/cert.pem` | No extra rule |
| XFTP split worker | No extra rule; only its root rule `rwc` | Canonical file-store root, owned by the service account with no group, other or set-ID permission bits, no symlink traversal |
| XFTP direct | No extra rule | File-store root as configured |
| PostgreSQL | Configured CA, cert, key, CRL, CRL directory and passfile; `sslrootcert=system` trust paths | Exact Unix socket file (when selected) and explicit `sslkeylogfile` (`rwc`) |

`ca.key`, backups and unrelated files must stay outside serving accounts'
visible paths. `WEB` paths are revealed only as configured; keep web
listeners disabled unless needed.

## PostgreSQL parsing

The sandbox parser accepts URI and keyword libpq connection formats,
quoted values, backslash escapes and percent decoding. It rejects
`service`/`PGSERVICE`, invalid or out-of-range decimal ports (ports must
be decimal integers from 1 through 65535), Unix socket hosts containing
control characters or `.`/`..` components, and unconfigured service
files. A Unix socket rule targets `.s.PGSQL.PORT` under the selected
absolute directory and adds the `unix` promise. TCP uses the normal
network promises. Service accounts should specify an explicit database
user and explicit passfile and TLS paths; home-relative implicit libpq
defaults are intentionally not unveiled and fail closed. With
`sslrootcert=system`, the policy includes `/etc/ssl/cert.pem` plus
nonempty `SSL_CERT_FILE` and `SSL_CERT_DIR` entries and does not consult
`SYSTEM_CERTIFICATE_PATH`. See
[service administration](../administration/storage.md) for database
role and file setup and [unveil policy](unveil.md) for trust-store
details.

## SMP listener note

The current TCP listener selects one resolved address family and prefers
IPv4 on OpenBSD because the system does not accept IPv4-mapped
connections on IPv6 sockets. Operators must advertise and firewall the
selected family; dual-family binding is not implemented and requires a
separate listener lifecycle change reviewed with native tests.

## Verification and status

The installed lifecycle test checks the exact process promise flags,
UID, routing domain, table and `p/U` state flags, worker count, split
upload and download, malformed worker protocol rejection and orderly
shutdown. Process flags cannot enumerate the actual unveiled path set;
use native tracing and negative path probes on an isolated OpenBSD guest
to verify the effective policy.

The policy is `implemented` in the current tree. Static checks are
`static-only`: they verify exact configuration paths, forbidden promise
omission, overlap rejection, set-ID ordering, PostgreSQL parsing and
trust-store synchronization. The lifecycle and binding suites are
`native-test-present`, but `current-commit-required` applies:
the 2026-12-27 release predates current exact promise comparisons, IPC
rejection probes and directory validation changes. The split worker is
`experimental`; QEMU arm64 results are diagnostic only, and native arm64
evidence remains pending. See the
[privilege matrix](privilege-matrix.md),
[testing guide](../development/testing.md) and
[threat model](threat-model.md).
