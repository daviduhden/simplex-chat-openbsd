# Privilege separation and sandboxing

OpenBSD service accounts, `rc.d`, `pledge(2)`, `unveil(2)`, and the pinned
`haskell-openbsd` bindings provide the security boundary in this repository.
The provided service definitions
run each server directly as its service account. Each `start` process
applies its own sandbox after parsing configuration. An optional experimental
XFTP file-worker process adds a separately confined role for the file store.

## Current privilege model

- The `smp_server` and `xftp_server` services run as `_simplexsmp` and
  `_simplexxftp` respectively. They bind unprivileged ports and never start as
  root through the supplied `rc.d` scripts.
- Configuration and state directories are owned by the corresponding service
  account and use mode `0700`. Services create files under
  `umask 077`.
- Administrative commands (`init`, `cert`, `delete`, and `database`) run with
  the caller's privileges because they generate keys, invoke the base-system
  `openssl(1)`, or perform database import/export steps. Run them as the
  service account using the restricted procedures in
  [services.md](services.md).
- The Chat CLI is not sandboxed. It must access user-selected profiles, export
  and download directories, SQLCipher or PostgreSQL files and sockets,
  proxies, transfers, and terminal devices. A policy based on native traces remains pending.
- `scripts/build.pl` and the build scripts run as an unprivileged builder on a
  disposable guest. They clear compiler, linker, loader, proxy, and XDG
  overrides before using the private toolchain.

## Pinned `haskell-openbsd` bindings

The server sandbox reuses
[haskell-openbsd](https://github.com/daviduhden/haskell-openbsd) at commit
`d081b2444b95a6536bc894b39dd61083e94bf340` (codeload archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`,
BSD-3-Clause). The archive is pinned in `sources/chat.tsv` and
`sources/mq.tsv`. The file `haskell-openbsd/openbsd.cabal` is listed in all four
package manifests. `sources/common.project` enables the package's
`openbsd80` flag, which exposes the typed 8.0 promise inventory (without the
legacy `exec` and `error` promises) and `getexecpath(3)`.

Both profiles apply the same maintained patch group
`patches/{chat,mq}/haskell-openbsd` during source preparation.

- `patch-openbsd_cabal` exposes `System.OpenBSD.Ipc` and `cbits/ipc.c` and
  records GHC 9.14 alongside the upstream GHC 9.10 compatibility target.
- `patch-add_cbits_ipc_c` adds bounded Unix-domain framing, single-descriptor
  `SCM_RIGHTS` passing with strict descriptor-count/truncation/`MSG_CMSG_CLOEXEC`
  and aligned control-buffer checks, `MSG_NOSIGNAL`, `unlinkat`-based relative
  removal, and a native `pledge`-constrained fork/exec helper used for
  independently confined roles.
- `patch-add_src_System_OpenBSD_Ipc_hs` wraps that framing, descriptor passing,
  relative `unlinkat`, and native per-child spawn with typed `Promise` values
  and bounded payloads.
- `patch-internal_initgroups_header` fixes the upstream `initgroups(3)` FFI
  header annotation to `unistd.h`.
- `patch-system_openbsd_hs` re-exports the IPC module from `System.OpenBSD`.

The shared SimpleXMQ series uses `System.OpenBSD.pledge`, `unveil`,
`lockUnveil`, and typed `Promise`/`Permission` values instead of local raw
`pledge`/`unveil` FFI declarations. The SimpleX policy layer handles
path validation, canonicalization, duplicate/covered-path merging, the
`rwc`-only permission restriction, PostgreSQL URI/keyword parsing, port and
Unix-socket host validation, service-file rejection, and fail-closed errors. The XFTP worker uses `System.OpenBSD.Ipc` and `unveilAndLock`.

The pinned toolchain uses GHC 9.14.2. Check the build log and native
lifecycle results for the exact commit, OpenBSD build, architecture and
storage variant before relying on any of these policies.

## Server sandbox matrix

`patch-src_Simplex_Messaging_Server_CLI_hs` adds the implementation and
`patch-src_Simplex_Messaging_Server_Main_hs` and
`patch-src_Simplex_FileTransfer_Server_Main_hs` apply it in the `start` path.
Both MQ and Chat use the same patches. The `System.OpenBSD` integration
is guarded by `#if defined(openbsd_HOST_OS)`
and fails closed if invoked on another platform. The XFTP PostgreSQL sandbox
import and helper are guarded by `#if defined(dbServerPostgres)`.

| Executable | Phase | Pledge promises | Unveiled paths and permissions | Justification and limits |
| --- | --- | --- | --- | --- |
| `smp-server start` | Before sandbox | none (ordinary process startup) | none | Reads and validates INI options, computes path allowlist, creates missing state/static directories. |
| `smp-server start` | Setup | `stdio rpath wpath cpath inet dns unveil` (and `unix` for a PostgreSQL Unix socket) | Config directory `r`, state directory `rwc`, `/dev/random` and `/dev/urandom` `r`, `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime` `r`, configured web static path `rwc`, web cert/key `r`, `/etc/ssl/cert.pem` and `SYSTEM_CERTIFICATE_PATH` `r` when `[NAMES]` is enabled, PostgreSQL socket `w`, TLS/passfile paths `r`, `sslkeylogfile` `rwc`, and CA paths when database mode is active | `unveil` is locked immediately after the allowlist. PostgreSQL connection strings are parsed before this phase. Service files and malformed ports or socket hosts reject startup. |
| `smp-server start` | Serving | `stdio rpath wpath cpath inet dns` plus `unix` for a PostgreSQL Unix socket | Locked allowlist above | No `exec`, `error`, `proc`, `prot_exec`, `id`, `chown`, or `flock`. Configuration directory is revealed as a directory, so keep offline CA keys out of it unless needed for a documented reload procedure. |
| `xftp-server start` (default) | Before sandbox | none (ordinary process startup) | none | Reads and validates INI options and creates missing state, storage, and static directories. |
| `xftp-server start` (default) | Setup | `stdio rpath wpath cpath inet dns unveil` (and `unix` for a PostgreSQL Unix socket) | Config directory `r`, state directory `rwc`, configured file store `rwc`, entropy, resolver, and timezone files `r`, configured web static `rwc`, web cert/key `r`, PostgreSQL socket `w` and configured TLS/passfile paths when database mode is active | The configured file store is revealed as a directory. Keep it dedicated and stable across restarts. No unlisted file store paths are readable. |
| `xftp-server start` (default) | Serving | `stdio rpath wpath cpath inet dns` plus `unix` for a PostgreSQL Unix socket | Locked allowlist above | No `exec`, `error`, `proc`, `prot_exec`, `id`, `chown`, or `flock`. A denied path lookup can fail without a pledge violation. |
| XFTP parent with `SIMPLEX_PRIVSEP=1` | Setup | `stdio rpath wpath cpath inet dns unix sendfd recvfd unveil` | Default server paths excluding the store | Rejects overlaps with the store before spawning the worker. |
| XFTP parent with `SIMPLEX_PRIVSEP=1` | Serving | `stdio rpath wpath cpath inet dns unix sendfd recvfd` | Locks the reduced server path list | Streams file data through descriptors received from the worker. |
| XFTP worker | After native spawn and before confinement | `stdio rpath wpath cpath unix sendfd recvfd unveil prot_exec` | Opens the canonical store directory | The dynamic loader needs the temporary `prot_exec` promise. |
| XFTP worker | Serving | `stdio rpath wpath cpath unix sendfd recvfd` | Canonical store root only, `rwc` | Same UID as the parent. Relative operations use a directory descriptor and refuse symlink traversal. |
| `simplex-chat` | All | Not applicable | Not sandboxed | Needs dynamic user-chosen paths, terminal ioctls, proxies, transfers, optional process launching, and database drivers. Separate native tracing is planned. |
| Administrative server commands | All | Not sandboxed | Caller-selected paths | `init`/`cert` invoke base `openssl(1)`. The `delete` and database commands may modify files or databases. Run them as the service account with `umask 077`. |

Allowed unveil permission letters are limited to `r`, `w`, and `c`. The letter `x` is
rejected because no `exec` promise is requested. Empty paths, control
characters, root rules, and invalid permission strings reject startup instead
of widening the sandbox. PostgreSQL ports must be decimal integers from 1 to
65535, and Unix socket host paths must be absolute paths without control
characters or `.`/`..` components. Service files are rejected in the sandboxed
start path.

On `start`, each server resolves all server and database rules before
creating the state, static site or direct file-store directories. Path
resolution errors abort startup. Database file rules never trigger
directory creation. The server resolves the rules again before applying
the sandbox. Keep parent directories under trusted ownership throughout
startup because these checks and directory creation are separate operations.

## Experimental XFTP file-store separation

`SIMPLEX_PRIVSEP=1` enables an opt-in, experimental split for `xftp-server`. The
default services use direct file access. An unset, empty or `0` value selects
direct access. Other values reject startup. Keep the split experimental
until the checks in [native-validation.md](native-validation.md) have run.

- Before the parent applies its own sandbox, it requires the configured
  normalized `[FILES] path` to be absolute and canonical. It rejects the
  filesystem root, parent components, symlink traversal and overlap with
  every other unveiled path in the parent list. It checks for overlap
  before and after creating server directories and checks the store root
  before and after creating it. It creates a CLOEXEC Unix `socketpair(2)`
  and uses the native `spawnPledged` helper to fork/exec the same
  `xftp-server` executable with `--privsep-file-worker FD ROOT`. The C
  helper validates arguments and closes every descriptor except standard
  streams and the IPC descriptor. The child exits with status 126 if
  clearing `FD_CLOEXEC` on the IPC descriptor or applying
  `pledge(NULL, execpromises)` fails before `execve(3)`. No Haskell code
  runs in the post-fork child. Each role starts its own threaded RTS.
  There is no persistent privileged supervisor.
- The fresh worker starts with `stdio rpath wpath cpath unix sendfd recvfd
  unveil prot_exec` (the transient `prot_exec` lets the dynamic loader map
  shared-library text), canonicalizes and validates the root, opens it with
  `O_DIRECTORY | O_NOFOLLOW`, locks `unveil` to that root with `rwc`, and
  reduces to `stdio rpath wpath cpath unix sendfd recvfd` before serving. Its
  serving state never receives `exec`, `error`, `proc`, `prot_exec`, or
  arbitrary filesystem promises.
- The parent withholds the file-store roots from `unveil`, so the
  network-facing process has no direct pathname access to stored files. It
  adds `unix sendfd recvfd` to its promises for the IPC channel. Stored
  content travels through file descriptors. Requests travel as
  versioned 8-bit-kind frames with a 12-byte header and a maximum 64 KiB
  payload over a socket with 30-second parent request timeouts and a
  30-second worker send timeout. The worker's blocking receive waits for the
  next request or EOF. The worker returns one file descriptor with
  `SCM_RIGHTS`. The parent streams reads/writes through that descriptor.
- Path requests are relative to the canonical root, reject NUL/control
  characters, empty/`.`/`..` components, and overlong paths, and refuse
  intermediate symlink components or non-regular open targets. Intermediate
  directories and the final component are opened with `O_NOFOLLOW`, using
  `openat(2)` relative to the root descriptor. Removal walks to the opened
  parent directory with `O_NOFOLLOW | O_DIRECTORY` and uses `unlinkat(2)`
  relative to that descriptor without following a final symbolic link.
  A rejected path returns an error on the current channel. A malformed
  frame, unexpected descriptor, oversized payload or disconnected peer
  ends the worker session. The parent records IPC failure and rejects
  subsequent operations on that worker.
- Both roles share one UID. Their separate pledge and unveil policies
  restrict operations and paths within that account.
  Store-log paths recorded under a different non-canonical prefix fail closed
  under the worker and must be migrated or rewritten before enabling it.

The SMP server's queue/message stores, listeners, and resolver remain in one
process. Splitting state stores into independently confined workers would
require a much larger protocol change. The
shared typed sandbox and native spawn/IPC helpers are reusable for a future
reviewed split.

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
See [native-validation.md](native-validation.md) for additional manual tests,
including the standalone `haskell-openbsd` suite.
