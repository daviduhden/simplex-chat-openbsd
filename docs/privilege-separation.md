# Service privileges and XFTP worker isolation

The supplied `rc.d` scripts start SMP and XFTP under separate service
accounts. Each server applies its own OpenBSD pledge and unveil policy
during `start`. **The default XFTP service accesses the file store
directly.** The optional `SIMPLEX_PRIVSEP=1` worker adds a second process
under the same XFTP account; it is an experimental pathname/descriptor
boundary, not a separate Unix identity.

See [release evidence](audit.md) for what actually ran, [service
setup](services.md) for accounts and ownership, the [architecture
guide](privsep-architecture.md) for lifecycle decisions, [IPC and
descriptor rules](privsep-ipc.md), [sandbox policy](sandbox.md), [GHC
runtime notes](ghc-runtime.md) and [the component provenance](haskell-openbsd.md).

## Process and privilege matrix

The service identity below names both the user and primary group.
Interactive and administrative commands inherit the caller's groups.
The policies in these tables describe static review of the current code;
exact promise sets and unveiled paths still require native validation.
The [2026-12-27 checks](audit.md#what-the-jobs-exercised) exercised Chat,
SMP, direct XFTP and an experimental split download on amd64.

| Process | Identity | Authority and limits |
| --- | --- | --- |
| `simplex-chat` | Interactive user | Runs outside the server sandbox. It needs terminal, profile files, network connections, downloads, exports and the selected database; no daemon-style process split is forced. |
| `smp_server` service | `_simplexsmp` | One unprivileged process handles listeners, queue and message stores, store logs, proxying and optional name resolution. SIGINT/SIGTERM trigger orderly shutdown that persists store state. |
| `xftp_server` service | `_simplexxftp` | One unprivileged process handles listeners, metadata and stored files by default. |
| XFTP parent with `SIMPLEX_PRIVSEP=1` | `_simplexxftp` | Handles network traffic, TLS, metadata and streaming; requests file operations through a private socket pair and receives one descriptor per open. It never unveils the file store, and handles SIGINT/SIGTERM by closing metadata and stats before stopping and reaping the worker. |
| XFTP file worker | `_simplexxftp` | Runs as a freshly executed `xftp-server --privsep-file-worker 3 ROOT` image. Opens, checks and removes entries under the canonical store root; no Internet or DNS promises and no `exec`/`error`/`proc`. |
| Server administration | Caller | `init`, `cert`, `delete` and database commands run outside the serving policy. Use the service account with `umask 077` for setup, renewal and database operations. Certificate operations invoke the base system's `/usr/bin/openssl`. |

**Avoid the top-level `delete` command on the packaged service paths.**
The service account can erase its configuration files but cannot remove
the configuration directory from the root-owned `/etc/simplex` parent.
Deletion can therefore stop after destroying credentials and before
removing state under `/var/simplex`. Keep the parent directories
protected. Follow the [package removal procedure](packaging.md#replace-or-remove)
and review retained data separately.

Configure unprivileged listener ports before starting either service.
Use mode `0700` for service directories and `0600` for private keys. The
supplied services set `umask 077` and permit forward database migrations
on startup. Back up state before upgrading. Keep the CA private key
offline because the server can read its configuration files. Service
privileges are separate from the [build, test and signing roles](security.md#permissions-and-sensitive-data).

## Server sandbox matrix

The setup column shows the initial promise set. Each network process
locks its path list before reducing its promises. For a PostgreSQL Unix
socket, add `unix` to both columns for SMP or direct XFTP. The split XFTP
parent always needs `unix` and `recvfd` for worker IPC; the worker needs
only `unix` and `sendfd`.

| Role | Setup promises | Serving promises |
| --- | --- | --- |
| SMP | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP, direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP, split parent | `stdio rpath wpath cpath inet dns unix recvfd unveil` | `stdio rpath wpath cpath inet dns unix recvfd` |
| XFTP worker | `stdio rpath wpath cpath unix sendfd unveil prot_exec` (exec ceiling) | `stdio rpath wpath cpath unix sendfd` |

No confined role requests `exec`, `error`, `proc`, `id`, `getpw`, `chown`,
`dpath`, `fattr` or `flock`. The freshly executed worker uses `prot_exec`
temporarily for dynamic loading and drops it before serving. `pledge(2)`
restricts operations. `unveil(2)` limits pathname access. Neither
mechanism revokes previously opened file descriptors.

### Paths and permissions

The path policy accepts only read (`r`), write (`w`) and create or remove
(`c`) permissions. A directory rule covers its contents. Keep writable
state and static sites separate from keys and configuration. Writable
rules are rejected if they equal, contain or are contained by a read-only
rule. Identical canonical rules merge their permissions; uncovered child
rules are dropped.

| Role or feature | Read-only paths | Writable paths |
| --- | --- | --- |
| Both network servers | Own INI (`smp-server.ini` or `file-server.ini`), shared `ca.crt`, `server.crt`, `server.key` and `fingerprint` in `cfgPath`; configured web cert/key; `/dev/random`, `/dev/urandom`, `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime` | State/log directory `logPath` (`rwc`) |
| Optional web service | Configured certificate and key | Configured static directory (`rwc`) |
| SMP with `[NAMES]` enabled or `[WEB] report_webhook` configured | Trust store selected by nonempty `SSL_CERT_FILE`/`SSL_CERT_DIR`, else nonempty `SYSTEM_CERTIFICATE_PATH`, else `/etc/ssl/cert.pem` | No extra rule |
| XFTP direct process or separate worker | No extra read-only rule | `[FILES] path` (`rwc`). The worker has only this rule. The split parent omits it. |
| PostgreSQL storage | Configured certificate, key, root CA, revocation files or directory, and password file | Exact Unix socket (`w`) when selected. Explicit `sslkeylogfile` (`rwc`) if configured. |

Before confinement the server reads its INI file and resolves the rules.
It rejects empty paths, control characters, root rules, parent components
(`..`) and invalid permission strings. It resolves and validates rule
syntax before creating server directories, then re-resolves every rule and
rejects writable/read-only overlap before applying and locking the unveil
rules. Creating a directory can therefore precede a later overlap
rejection. Canonicalization failures abort startup. Set-ID execution is
rejected before directory creation, worker startup or sandboxing.
Database file rules never cause directory creation. Use trusted parent
directories throughout startup because checking a path and creating it are
separate operations.

### PostgreSQL

The `dbServerPostgres` build guard enables the database policy. SMP
activates it for database-backed queues or messages. XFTP activates it
for database-backed file metadata. The CLI parses URI and keyword forms
of `db_connection` and selected libpq environment variables. Service
file references are rejected. Port numbers must be decimal integers
from 1 through 65535. A Unix socket host must be an absolute directory
without control characters or `.` and `..` components. A socket rule
targets `.s.PGSQL.PORT` under the selected directory. The rule does not
grant access to the whole directory or the database cluster. TCP uses the
existing network promises. With `sslrootcert=system`, the policy includes
`/etc/ssl/cert.pem` and configured `SSL_CERT_FILE` or `SSL_CERT_DIR` paths,
matching the TLS trust-store selection used by the NAMES resolver and
report webhook client.
Specify an explicit database user and explicit passfile/TLS paths; implicit
home-relative libpq defaults are not unveiled. Avoid TLS key logging in
production. Review the effective environment together with the INI file
and use separate least-privilege roles.

## Experimental XFTP file-store separation

`SIMPLEX_PRIVSEP=1` enables the worker. An unset, empty or `0` value
selects direct storage. Other values reject startup. Keep the default
service definition unchanged when testing the split separately. Once
selected, the split mode never falls back to direct storage.

1. **Validate the store.** The normalized path must be absolute and
   canonical. Reject the filesystem root, parent components, symlink
   traversal and overlap with any other parent rule. The root must be a
   directory owned by the service user with no group, other or set-ID
   permission bits (`0700` recommended). Check overlap before and after creating
   server directories and check the store root before and after creating
   it. Existing store logs must use the same path.
2. **Start a new process.** The parent creates a close-on-exec Unix
   socket pair with send and receive deadlines, obtains its canonical
   executable path, and calls the native `spawnPledged` helper. The
   helper snapshots a filtered environment, blocks signals around fork,
   closes all child descriptors except standard streams and the IPC
   endpoint (normalized to fd 3), applies exec promises, resets signal
   state and executes the same `xftp-server` binary with
   `--privsep-file-worker 3 ROOT`. Setup/exec errors travel over a
   close-on-exec error pipe and the child is reaped.
3. **Confine the worker.** The worker dispatch happens before logging or
   configuration initialization. It validates that fd 3 is a socket,
   opens the canonical root with `O_DIRECTORY | O_NOFOLLOW`, verifies the
   directory owner/private mode, locks its single unveil rule and reduces
   its promises. A successful `SXFTW1` handshake selects the worker for
   file operations. The parent then applies its own serving policy.
4. **Serve requests.** Paths are relative ASCII paths under the pre-opened
   directory. The worker rejects empty and dot components, parent
   traversal, control characters and paths longer than 4,096 bytes on the
   wire. It opens components with `openat(2)` and `O_NOFOLLOW`, requires
   regular files before passing a descriptor, and removes using
   `unlinkat(2)` relative to the opened parent directory without
   following a final symbolic link.
5. **Stop and fail closed.** The parent closes its endpoint and reaps the
   worker with a bounded wait when the server finishes. A clean EOF
   exits normally; malformed frames and protocol violations exit
   nonzero. Transport failure marks the worker unavailable and further
   storage requests fail; restarting the service is required. There is
   no direct-access fallback.

IPC uses a 12-byte header, versioned message kinds and a maximum payload
of 64 KiB. A successful open returns one regular-file descriptor via
`SCM_RIGHTS`. The binding checks control messages on every receive chunk,
sets `FD_CLOEXEC` (`MSG_CMSG_CLOEXEC` plus explicit fcntl), closes all
rejected descriptors and enforces whole-frame deadlines. The worker is
serialized over one lock for control operations; file bytes are streamed
directly on returned descriptors outside that lock. Parent error payloads
must be printable ASCII and at most 512 bytes.

The split restricts direct pathname access. A compromised parent could
still request legitimate store operations and use descriptors it already
holds. It shares the worker's UID and can read the credentials needed for
serving. A worker that dies while serving leaves metadata operations
running but all file operations fail until restart. Native validation of
worker death, malformed frames, store ownership, and both storage variants
on amd64 remains required. Arm64 validation remains pending; do not claim
arm64 behavior without non-emulated native evidence from an authorized
host and a reviewed native runner path.

## Implementation references

Both `sources/chat.tsv` and `sources/mq.tsv` pin
[haskell-openbsd](https://github.com/daviduhden/haskell-openbsd/tree/d081b2444b95a6536bc894b39dd61083e94bf340)
at `d081b2444b95a6536bc894b39dd61083e94bf340`, archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
The shared Cabal project enables `+openbsd80` and pins Hackage index state.
See [haskell-openbsd component](haskell-openbsd.md) for module and patch
provenance.

| Source in the prepared tree | Responsibility |
| --- | --- |
| `Simplex.Messaging.Server.CLI` | Shared rule validation, overlap rejection, set-ID rejection, PostgreSQL parsing and typed pledge/unveil operations under `openbsd_HOST_OS` |
| `Simplex.Messaging.Server.Main` and `Simplex.FileTransfer.Server.Main` | Server-specific exact file paths, startup order and SIGTERM handling |
| `Simplex.Messaging.Server` and `Simplex.FileTransfer.Server` | Orderly SIGINT/SIGTERM shutdown paths |
| `Simplex.FileTransfer.Server.Privsep` | Store validation, spawn handshake, request/reply validation, worker lifecycle and no-fallback storage wrappers |
| `System.OpenBSD.Ipc` and `cbits/ipc.c` | Typed wrappers, native spawn, message framing, descriptor passing and relative removal |

Both profiles apply identical `haskell-openbsd` patches, including IPC
tests, signal/descriptor hardening and native suite coverage. See the
[patch review](openbsd-patches.md) for the other changes.

## Native regression matrix

`scripts/test-packages.sh` exercises the installed package in a disposable
OpenBSD guest using routing domain 99. These are acceptance criteria.
Only a successful run on the exact candidate provides native evidence.

| Scope | Required observation | Remaining coverage |
| --- | --- | --- |
| SMP and XFTP, both variants | Each default service has one process under its assigned UID before and after restart. The exact serving promises match the matrix, with `p` and `U` in the process state. | Inspect actual unveiled paths and transient startup promises with native tracing. Process flags alone cannot identify individual paths. |
| PostgreSQL, both servers | Reject `PGSERVICE`, port 0, port 65536, nonnumeric ports and Unix socket paths containing `..`. Each case requires the expected error and exit status 1. A local socket works with the dedicated service roles. | Remote TLS, multiple hosts and certificate overrides require separate tests. |
| XFTP configuration | Reject invalid opt-in values, a store overlapping server state, a symlinked root and an unsafe store owner/mode before serving. | Check side effects on absent directories and concurrent path changes separately. |
| XFTP worker IPC | The service account starts the installed worker on a private socket pair. Check handshake, nested lookup, invalid paths, symlink handling, removal and nonzero failure on an oversized frame. | Native unit tests cover framing/descriptor ownership/spawn; test ancillary truncation, leaks, interrupted requests and worker death separately. |
| XFTP split during transfer | A real server spawns one worker child. Both roles keep the expected UID, routing domain, exact promises and locked unveil before and after upload/download. Compare received bytes with the pre-restart and split uploads and require orderly SIGTERM shutdown and reaping of both roles. | Test worker death, quota, expiry, failure recovery and additional RTS capability counts separately. |

The default services remain independent of the experimental worker. See
the [native runbook](native-validation.md) for additional manual tests,
the [testing guide](privsep-testing.md), and the [test inventory](test-inventory.md)
for the binding suite.
