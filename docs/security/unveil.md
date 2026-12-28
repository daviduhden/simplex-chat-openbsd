# Unveil path policy

`unveil(2)` limits pathname access after rules are installed and locked.
The server start paths reveal exact configuration, credential, runtime
and database files instead of whole directories, accept only read,
write and create permissions, and fail closed on invalid input or native
errors. Unveiling does not revoke descriptors opened before the call and
does not restrict operations within a permitted path. See
[sandboxing](sandboxing.md), [pledge policy](pledge.md),
[privilege matrix](privilege-matrix.md) and
[testing](../development/testing.md).

## Policy rules and ordering

- **Permissions.** Only `r`, `w` and `c` are accepted. Execute (`x`) is
  never granted by server rules. Empty permission strings, embedded NUL
  bytes and any other character are rejected.
- **Exact-file configuration policy.** Serving start paths unveil the
  exact INI file (`smp-server.ini` or `file-server.ini`), `ca.crt`,
  `server.crt`, `server.key` and `fingerprint` under `cfgPath`, plus
  configured web certificate and key files. The configuration directory
  itself is not revealed. Keep `ca.key`, backups and unrelated files
  outside serving-account visible paths. Reveal `WEB` paths only as
  configured and keep web listeners disabled unless needed.
- **Directory rules.** A directory rule covers its contents. Keep
  writable state and static sites separate from keys and configuration.
  Writable and read-only rules may not overlap, while two writable
  directories may nest, for example a web static directory under the
  state directory.
- **Canonicalization.** Reject empty paths, root `/`, control
  characters, `..` components and invalid permissions. Convert relative
  paths to absolute paths, canonicalize and normalize them, and reject a
  path that canonicalizes to `/`. Install rules with the canonical path
  spelling rather than an alias.
- **Merging and overlap.** Merge duplicate canonical paths by unioning
  permissions. Reject any rule where a writable (`w` or `c`) path equals,
  contains or is contained by a read-only (`r`) path. Discard child rules
  already covered by a parent directory rule with the same permissions.
  A later `unveil` call for an existing path can replace permissions, so
  merge and overlap checks make policy independent of call order.
- **Set-ID execution.** Refuse execution from a set-user-ID or
  set-group-ID image using `issetugid(2)` before creating directories,
  starting a worker or applying rules. The check runs before directory
  preparation and again during sandbox application.
- **Ordering.** Validate rule syntax and path form, including set-ID
  rejection, before creating server directories. Create directories only
  for server `rwc` rules; database file rules never create directories.
  Re-resolve every path and run full writable/read-only overlap
  validation before applying and locking unveil rules. Directory creation
  can therefore precede a later overlap rejection. XFTP split mode
  checks store-root isolation before and after directory preparation and
  validates the root before and after creating it. Parent directories
  must be trusted because validation and creation are separate
  operations.
- **Lock and fail closed.** Apply the initial pledge set with `unveil`,
  install every canonical rule, lock unveil irreversibly, then reduce to
  the final serving promise set. Any failed native call aborts startup;
  there is no unconfined fallback.

## Trust stores

The SMP NAMES resolver and report webhook client select a trust store
when `[NAMES] enable = on` or `[WEB] report_webhook` is configured. The
precedence is:

1. Nonempty `SSL_CERT_FILE` and/or nonempty path entries from
   `SSL_CERT_DIR` (colon-separated, skipping empty entries). When any
   such path exists, all of them are unveiled read-only and later
   fallbacks are ignored.
2. Otherwise a nonempty `SYSTEM_CERTIFICATE_PATH`, unveiled read-only.
3. Otherwise `/etc/ssl/cert.pem`, unveiled read-only.

PostgreSQL `sslrootcert=system` has a different rule. It always includes
`/etc/ssl/cert.pem` plus any nonempty `SSL_CERT_FILE` and each nonempty
colon-separated `SSL_CERT_DIR` entry. It does not use
`SYSTEM_CERTIFICATE_PATH`. An explicit `sslrootcert` or `PGSSLROOTCERT`
path instead unveils only that configured path read-only.

## PostgreSQL, XFTP and path summary

| Role and feature | Read-only paths | Writable paths (`w`/`c`) |
| --- | --- | --- |
| SMP and XFTP services | Exact INI, `ca.crt`, `server.crt`, `server.key`, `fingerprint`; optional web cert/key; `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime`; `/dev/random` and `/dev/urandom` | `logPath` (`rwc`), optional web static directory (`rwc`) |
| SMP NAMES or report webhook | Selected trust store from the precedence above (`r`) | None |
| XFTP direct | No extra rule | Configured file-store root (`rwc`) |
| XFTP split parent | No store-root rule | No store-root rule; receives descriptors instead |
| XFTP split worker | Only its single root rule (`rwc`) | Canonical file-store root (`rwc`) |
| PostgreSQL | Configured `sslcert`, `sslkey`, root CA, `sslcrl`, `sslcrldir`, passfile; `sslrootcert=system` trust paths | Exact Unix socket file (`w`) when selected; explicit `sslkeylogfile` (`rwc`) |

PostgreSQL connection parsing accepts URI and keyword formats, quoted
values, backslash escapes and percent decoding. It rejects
`service`/`PGSERVICE`, invalid ports outside 1 through 65535, Unix socket
hosts with control characters or `.`/`..` components, and unconfigured
service files. A Unix socket rule targets `.s.PGSQL.PORT` under the
selected absolute directory and grants access to that file, not the whole
directory or cluster. TCP uses the normal network promises. Specify an
explicit database user and explicit passfile and TLS paths; implicit
home-relative libpq defaults are not unveiled and fail closed. Avoid TLS
key logging in production. See
[service administration](../administration/storage.md).

The XFTP split worker requires a canonical absolute store root that is
not `/`, has no `..` or symlink traversal, is owned by the effective
service user, and has no group, other or set-ID permission bits. Mode
`0700` is recommended and is applied when the worker creates a missing
root. The worker opens the root with `O_DIRECTORY` and `O_NOFOLLOW`, with
close-on-exec, revalidates the opened descriptor, then locks a single
unveil rule for the root with read, write and create permissions. The
split parent does not unveil the root. Relative worker paths must be
ASCII paths of at most 4,096 bytes with nonempty components and no `.`,
`..` or control characters; each component is opened with `openat(2)`
and `O_NOFOLLOW`, regular files only are returned, and removal uses
`unlinkat(2)` relative to the opened parent directory.

The default `rc.d` XFTP service does not set `SIMPLEX_PRIVSEP`. Unset,
empty or `0` values select direct storage and unveil the configured store
root in the single serving process. `1` enables the experimental split;
any other value aborts startup. Keep the default service definition
unchanged while evaluating the split.

## Limits and verification

Process promise flags record that unveil is locked but do not enumerate
the actual visible path set. Use `ktrace(1)` or equivalent native tracing
on an isolated OpenBSD guest together with positive and negative
filesystem probes for the configured features, including certificate
renewal, remote TLS, resolver paths and database credentials. Check
set-ID rejection and unsafe store ownership or mode through startup
failure tests.

The policy is `implemented`. Static checks are `static-only` and cover
permission restrictions, exact configuration files, overlap rejection,
set-ID ordering, PostgreSQL parsing and trust-store synchronization. The
installed lifecycle harness is `native-test-present` for store-root
ownership, mode, symlink and overlap rejection and exact promise flags,
but `current-commit-required` applies: the 2026-12-27 release
predates the current directory validation and exact promise changes.
Path-by-path visibility remains a manual tracing requirement. See the
[privilege matrix](privilege-matrix.md),
[testing guide](../development/testing.md) and
[threat model](threat-model.md).
