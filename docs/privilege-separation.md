# Service privileges and XFTP worker isolation

The supplied `rc.d` scripts start SMP and XFTP under separate service
accounts. Each server applies its own OpenBSD policy during `start`.
**The default XFTP service accesses the file store directly.** The
optional worker adds a second process under the same XFTP account.

This page describes the implemented policy and the tests required to
verify it. See [release evidence](audit.md) for what actually ran and
[service setup](services.md) for accounts, ownership and configuration.

## Process and privilege matrix

The service identity below names both the user and primary group.
Interactive and administrative commands inherit the caller's groups.
The policies in these tables describe static review of the current code.
The [2026-12-27 checks](audit.md#what-the-jobs-exercised) exercised Chat,
SMP, direct XFTP and an experimental split download on amd64. Exact
promise sets for this revision still require native validation.

| Process | Identity | Authority and limits |
| --- | --- | --- |
| `simplex-chat` | Interactive user | Runs outside the server sandbox. It needs profile files, terminal devices, network connections, downloads, exports and the selected database. |
| `smp_server` service | `_simplexsmp` | One unprivileged process handles listeners, queue and message stores, proxying and optional name resolution. |
| `xftp_server` service | `_simplexxftp` | One unprivileged process handles listeners, metadata and stored files by default. |
| XFTP parent with `SIMPLEX_PRIVSEP=1` | `_simplexxftp` | Handles network traffic and metadata. Requests file operations through a private socket and streams data through returned descriptors. |
| XFTP file worker | `_simplexxftp` | Opens, checks and removes entries under the configured store. It has no Internet socket or DNS promise. |
| Server administration | Caller | `init`, `cert`, `delete` and database commands run outside the serving policy. Use the service account with `umask 077` for setup, renewal and database operations. Certificate operations invoke the base system's `/usr/bin/openssl`. |

**Avoid the top-level `delete` command on the packaged service paths.**
The service account can erase its configuration files but cannot remove
the configuration directory from the root-owned `/etc/simplex` parent.
Deletion can therefore stop after destroying credentials and before
removing state under `/var/simplex`. Keep the parent directories protected.
Follow the [package removal procedure](packaging.md#replace-or-remove)
and review retained data separately.

Configure unprivileged listener ports before starting either service.
Use mode `0700` for service directories and `0600` for private keys.
The supplied services set `umask 077` and permit forward database
migrations on startup. Back up state before upgrading. Keep the CA
private key offline because the server can read its configuration
directory. Service privileges are separate from the [build, test and
signing roles](security.md#permissions-and-sensitive-data).

## Server sandbox matrix

The setup column shows the initial promise set. Each network process
locks its path list before reducing its promises. For a PostgreSQL Unix
socket, add `unix` to both columns for SMP or direct XFTP. The split XFTP
parent already needs `unix` for IPC.

| Role | Setup promises | Serving promises |
| --- | --- | --- |
| SMP | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP, direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP, split parent | `stdio rpath wpath cpath inet dns unix sendfd recvfd unveil` | `stdio rpath wpath cpath inet dns unix sendfd recvfd` |
| XFTP worker | `stdio rpath wpath cpath unix sendfd recvfd unveil prot_exec` | `stdio rpath wpath cpath unix sendfd recvfd` |

No confined role requests `exec` or `error`. The freshly executed worker
uses `prot_exec` temporarily for dynamic loading and drops it before
serving. `pledge(2)` restricts operations. `unveil(2)` limits pathname
access. Neither mechanism revokes previously opened file descriptors.

### Paths and permissions

The path policy accepts only read (`r`), write (`w`) and create or remove
(`c`) permissions. A directory rule covers its contents. Keep writable
state and static sites separate from keys and configuration. Identical
rules merge their permissions, so overlapping paths can grant more access
than either feature requires alone.

| Role or feature | Read-only paths | Writable paths |
| --- | --- | --- |
| Both network servers | Configuration directory, `/dev/random`, `/dev/urandom`, `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime` | State directory (`rwc`) |
| Optional web service | Configured certificate and key | Configured static directory (`rwc`) |
| SMP with `[NAMES]` enabled | `/etc/ssl/cert.pem` and nonempty `SYSTEM_CERTIFICATE_PATH` | No extra rule |
| XFTP direct process or separate worker | No extra read-only rule | `[FILES] path` (`rwc`). The worker has only this rule. The split parent omits it. |
| PostgreSQL storage | Configured certificate, key, root CA, revocation files or directory, and password file | Exact Unix socket (`w`) when selected. Explicit `sslkeylogfile` (`rwc`) if configured. |

Before confinement the server reads its INI file and resolves the rules.
It rejects empty paths, control characters, filesystem root rules and
invalid permission strings. It checks server and database rules before
creating server directories, then resolves the rules again before
applying them. Canonicalization failures abort startup. Database file
rules never cause directory creation. Use trusted parent directories
throughout startup because checking a path and creating it are separate
operations.

### PostgreSQL

The `dbServerPostgres` build guard enables the database policy. SMP
activates it for database-backed queues or messages. XFTP activates it
for database-backed file metadata. The CLI parses URI and keyword forms
of `db_connection` and selected libpq environment variables. Service
file references are rejected. Port numbers must be decimal integers
from 1 through 65535. A Unix socket host must be an absolute directory
without control characters or `.` and `..` components.

A socket rule targets `.s.PGSQL.PORT` under the selected directory.
The rule does not grant access to the whole directory or the database
cluster. TCP uses the existing network promises. With
`sslrootcert=system`, the policy includes `/etc/ssl/cert.pem` and
configured `SSL_CERT_FILE` or `SSL_CERT_DIR` paths. Avoid TLS key
logging in production. Review the effective environment together with
the INI file and use separate least-privilege roles.

## Experimental XFTP file-store separation

`SIMPLEX_PRIVSEP=1` enables the worker. An unset, empty or `0` value
selects direct storage. Other values reject startup. Keep the default
service definition unchanged when testing the split separately.

1. **Validate the store.** The normalized path must be absolute and
   canonical. Reject the filesystem root, parent components, symlink
   traversal and overlap with any other parent rule. Check overlap before
   and after creating server directories and check the store root before
   and after creating it. Existing store logs must use the same path.
2. **Start a new process.** The parent creates a close-on-exec Unix
   socket pair. The native `spawnPledged` helper forks and closes all
   child descriptors except the standard streams and IPC endpoint. The
   child exits with status 126 if clearing `FD_CLOEXEC` on that endpoint
   or applying `pledge(NULL, execpromises)` fails. It executes the same
   `xftp-server` binary with `--privsep-file-worker FD ROOT`. No Haskell
   code runs between the fork and execution of the new process image.
3. **Confine the worker.** The worker opens the canonical directory
   with `O_DIRECTORY | O_NOFOLLOW`, locks its single unveil rule and
   reduces its promises. A successful handshake selects the worker for
   file operations. The parent then applies its own serving policy.
4. **Serve requests.** Paths are relative to the pre-opened directory.
   The worker rejects empty and dot components, parent traversal,
   control characters and paths longer than 4,096 bytes on the wire.
   It opens components with `openat(2)` and `O_NOFOLLOW` and requires
   regular files before passing a descriptor. Removal uses `unlinkat(2)`
   relative to the opened parent directory, without following a final
   symbolic link.

IPC uses a 12-byte header, versioned message kinds and a maximum payload
of 64 KiB. A successful open returns one descriptor via `SCM_RIGHTS`.
The binding checks the received descriptor count and truncation flags
and requests `MSG_CMSG_CLOEXEC`. The parent has 30-second socket send
and receive timeouts. The worker has a 30-second send timeout and waits
for the next request or EOF. A transfer can span many socket operations
and exceed 30 seconds.

A rejected path returns an operation error. An oversized frame,
unexpected incoming descriptor or broken connection ends the worker
session. After a transport failure the parent marks the worker unavailable
and refuses subsequent requests through it. The split restricts direct
pathname access. A compromised parent could still request legitimate
store operations and use descriptors it already holds. It shares the
worker's UID and can read the credentials needed for serving.

## Implementation references

Both `sources/chat.tsv` and `sources/mq.tsv` pin
[haskell-openbsd](https://github.com/daviduhden/haskell-openbsd/tree/d081b2444b95a6536bc894b39dd61083e94bf340)
at `d081b2444b95a6536bc894b39dd61083e94bf340`, archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
The shared Cabal project enables `+openbsd80`.

| Source in the prepared tree | Responsibility |
| --- | --- |
| `Simplex.Messaging.Server.CLI` | Shared rule validation, PostgreSQL parsing, typed pledge and unveil operations under `openbsd_HOST_OS` |
| `Simplex.Messaging.Server.Main` and `Simplex.FileTransfer.Server.Main` | Server-specific paths and startup order |
| `Simplex.FileTransfer.Server.Privsep` | Store validation, spawn handshake, request handling and worker lifecycle |
| `System.OpenBSD.Ipc` and `cbits/ipc.c` | Typed wrappers, native spawn, message framing, descriptor passing and relative removal |

Both profiles apply identical `haskell-openbsd` patches, including the
`initgroups(3)` header correction and case-count output in the native
suite. See the [patch review](openbsd-patches.md) for the other changes.

## Native regression matrix

`scripts/test-packages.sh` exercises the installed package in a disposable
OpenBSD guest using routing domain 99. These are acceptance criteria.
Only a successful run on the exact candidate provides native evidence.

| Scope | Required observation | Remaining coverage |
| --- | --- | --- |
| SMP and XFTP, both variants | Each default service has one process under its assigned UID before and after restart. The exact serving promises match the matrix, with `p` and `U` in the process state. | Inspect the actual unveiled paths and transient startup promises with native tracing. The process flags alone cannot identify individual paths. |
| PostgreSQL, both servers | Reject `PGSERVICE`, port 0, port 65536, nonnumeric ports and a Unix socket path containing `..`. Each case requires the expected error and exit status 1. A local socket works with the dedicated service roles. | Remote TLS, multiple hosts and certificate overrides require separate tests. |
| XFTP configuration | Reject invalid opt-in values, a store overlapping server state and a symlinked root before serving. | Check side effects on absent directories and concurrent path changes separately. |
| XFTP worker IPC | The service account starts the installed worker on a private socket pair. Check handshake, nested lookup, invalid paths, symlink handling, removal and shutdown on an oversized frame. | This direct probe bypasses the native spawn helper. Test ancillary descriptor truncation, leaks, interrupted requests and worker death separately. |
| XFTP split during transfer | A real server spawns one direct worker child. Both roles keep the expected UID, routing domain, exact promises and locked unveil before and after download. Compare received bytes with the pre-restart upload and require shutdown of both roles. | Test uploads through the worker, quota, expiry, failure recovery and both RTS capability counts separately. |

The default services remain independent of the experimental worker.
See the [native runbook](native-validation.md) for additional manual tests
and the [test inventory](test-inventory.md) for the separate binding suite.
