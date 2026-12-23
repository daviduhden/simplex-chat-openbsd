# Privilege separation and sandboxing

OpenBSD service accounts, `rc.d`, `pledge(2)`, `unveil(2)`, and the pinned
`haskell-openbsd` bindings provide the security boundary in this repository.
There is no privileged parent daemon process: the provided service definitions
run the server directly as an unprivileged account, and each `start` process
applies its own sandbox after parsing configuration. An optional experimental
XFTP file-worker process adds a separately confined role for the file store.

## Current privilege model

- The `smp_server` and `xftp_server` services run as `_simplexsmp` and
  `_simplexxftp` respectively. They bind unprivileged ports and never start as
  root through the supplied `rc.d` scripts.
- Configuration and state directories are owned by the corresponding service
  account and use mode `0700`; state files and new files are created under
  `umask 077`.
- Administrative commands (`init`, `cert`, `delete`, and `database`) run with
  the caller's privileges because they generate keys, invoke the base-system
  `openssl(1)`, or perform database import/export steps. Run them as the
  service account using the restricted procedures in
  [services.md](services.md).
- The Chat CLI is not sandboxed. It must access user-selected profiles, export
  and download directories, SQLCipher or PostgreSQL files and sockets,
  proxies, transfers, and terminal devices. A static allowlist would break
  legitimate use; a future trace-derived policy is documented as pending work.
- `scripts/build.pl` and the build scripts run as an unprivileged builder on a
  disposable guest; they clear compiler, linker, loader, proxy, and XDG
  overrides before using the private toolchain.

## Pinned `haskell-openbsd` bindings

The server sandbox reuses
[haskell-openbsd](https://github.com/daviduhden/haskell-openbsd) at commit
`d081b2444b95a6536bc894b39dd61083e94bf340` (codeload archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`,
BSD-3-Clause). The archive is pinned in `sources/chat.tsv` and
`sources/mq.tsv`; `haskell-openbsd/openbsd.cabal` is listed in all four
package manifests. `sources/common.project` enables the package's
`openbsd80` flag, which exposes the typed 8.0 promise inventory (without the
legacy `exec` and `error` promises) and `getexecpath(3)`.

Both profiles apply the same maintained patch group
`patches/{chat,mq}/haskell-openbsd` during source preparation:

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
`pledge`/`unveil` FFI declarations. The policy layer remains local to SimpleX:
path validation, canonicalization, duplicate/covered-path merging, the
`rwc`-only permission restriction, PostgreSQL URI/keyword parsing, port and
Unix-socket host validation, service-file rejection, and fail-closed errors are
unchanged. The XFTP worker uses `System.OpenBSD.Ipc` and `unveilAndLock`.

The library and its patches have been reviewed statically for GHC 9.14.2
(`base-4.22.1.0`, `unix-2.8.8.0`, `bytestring-0.12.2.0`) and the pinned C23
compilation assumptions, but they have not been compiled natively here;
OpenBSD 8.0-stable/current builds and tests on amd64 and arm64 are still
required.

## Server sandbox matrix

`patch-src_Simplex_Messaging_Server_CLI_hs` adds the implementation and
`patch-src_Simplex_Messaging_Server_Main_hs` and
`patch-src_Simplex_FileTransfer_Server_Main_hs` apply it in the `start` path.
The patch is shared by the standalone MQ and vendored Chat SimpleXMQ series;
the `System.OpenBSD` integration is guarded by `#if defined(openbsd_HOST_OS)`
and fails closed if invoked on another platform. The XFTP PostgreSQL sandbox
import and helper are guarded by `#if defined(dbServerPostgres)`.

| Executable | Phase | Pledge promises | Unveiled paths and permissions | Justification and limits |
| --- | --- | --- | --- | --- |
| `smp-server start` | Before sandbox | none (ordinary process startup) | none | Reads and validates INI options, computes path allowlist, creates missing state/static directories. |
| `smp-server start` | Setup | `stdio rpath wpath cpath inet dns unveil` (and `unix` when PostgreSQL storage is active) | Config directory `r`; state directory `rwc`; `/dev/random` and `/dev/urandom` `r`; `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime` `r`; configured web static path `rwc`; web cert/key `r`; `/etc/ssl/cert.pem` and `SYSTEM_CERTIFICATE_PATH` `r` when `[NAMES]` is enabled; PostgreSQL socket `w`, TLS/passfile paths `r`, `sslkeylogfile` `rwc`, and CA paths when database mode is active | `unveil` is locked immediately after the allowlist. PostgreSQL connection strings are parsed before this phase; service files and malformed ports or socket hosts reject startup. |
| `smp-server start` | Serving | `stdio rpath wpath cpath inet dns` plus `unix` only for PostgreSQL database mode | Locked allowlist above | No `exec`, `error`, `proc`, `prot_exec`, `id`, `chown`, or `flock`; deny all unlisted paths and operations. Configuration directory is revealed as a directory, so keep offline CA keys out of it unless needed for a documented reload procedure. |
| `xftp-server start` (default) | Before sandbox | none (ordinary process startup) | none | Reads and validates INI options and creates missing state, storage, and static directories. |
| `xftp-server start` (default) | Setup | `stdio rpath wpath cpath inet dns unveil` (and `unix` when file database storage is active) | Config directory `r`; state directory `rwc`; configured file store `rwc`; entropy, resolver, and timezone files `r`; configured web static `rwc`; web cert/key `r`; PostgreSQL socket `w` and configured TLS/passfile paths when database mode is active | The configured file store is revealed as a directory; keep it dedicated and stable across restarts. No unlisted file store paths are readable. |
| `xftp-server start` (default) | Serving | `stdio rpath wpath cpath inet dns` plus `unix` only for PostgreSQL database mode | Locked allowlist above | No `exec`, `error`, `proc`, `prot_exec`, `id`, `chown`, or `flock`; all unwrapped file and network operations abort the process. |
| `xftp-server start` (`SIMPLEX_PRIVSEP=1`, experimental) | Setup | Native spawn applies `stdio rpath wpath cpath unix sendfd recvfd unveil prot_exec` exec promises to the worker before `execve` (the transient `prot_exec` covers dynamic-loader text mappings); parent setup uses the normal base set plus `unix sendfd recvfd unveil` | Parent allowlist omits the file-store directory and adds `unix`, `sendfd`, and `recvfd` to the serving set; worker unveils only the canonical file-store root with `rwc` and drops to `stdio rpath wpath cpath unix sendfd recvfd` | Worker opens files relative to a pre-opened root directory descriptor with `O_NOFOLLOW`, validates relative paths, and passes one descriptor per bounded frame. Same UID as parent; not a replacement for a separate account or a full native audit. |
| `simplex-chat` | All | Not applicable | Not sandboxed | Needs dynamic user-chosen paths, terminal ioctls, proxies, transfers, optional process launching, and database drivers. Separate native tracing is planned. |
| Administrative server commands | All | Not sandboxed | Caller-selected paths | `init`/`cert` invoke base `openssl(1)`; `delete` and database commands may modify files or databases. Run them as the service account with `umask 077`. |

Allowed unveil permission letters are limited to `r`, `w`, and `c`; `x` is
rejected because no `exec` promise is requested. Empty paths, NUL/CR/LF
characters, root rules, and invalid permission strings reject startup instead
of widening the sandbox. PostgreSQL ports must be decimal integers from 1 to
65535, and Unix socket host paths must be absolute paths without control
characters or `.`/`..` components. Service files are rejected in the sandboxed
start path.

## Experimental XFTP file-store separation

`SIMPLEX_PRIVSEP=1` enables an opt-in, experimental split for `xftp-server`; the
default service definitions and all other values keep the original direct
file-store access path. It is not enabled in the production profiles and must
not be treated as validated until the native checks in
[native-validation.md](native-validation.md) have run.

- Before the parent applies its own sandbox, it requires the configured
  `[FILES] path` to be absolute, not `/`, normalized, and already canonical
  (symlink traversal is rejected), and rejects overlap with every other
  unveiled path in the parent list. It creates a CLOEXEC Unix `socketpair(2)`,
  and uses the native `spawnPledged` helper to fork/exec the same
  `xftp-server` executable with `--privsep-file-worker FD ROOT`. The C
  helper pre-validates arguments, closes every descriptor except standard
  streams and the IPC descriptor, calls `pledge(NULL, execpromises)` for the
  child only, and calls `execve(3)`; no Haskell code runs in the post-fork
  child, so the server's threaded RTS capabilities are not shared across the
  split. There is no persistent privileged supervisor.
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
  content is never copied through IPC: open/exists/remove requests travel as
  versioned 8-bit-kind frames with a 12-byte header and a maximum 64 KiB
  payload over a socket with 30-second parent request timeouts and a
  30-second worker send timeout; the worker's blocking receive waits for the
  next request or EOF. The worker returns one file descriptor with
  `SCM_RIGHTS`; the parent streams reads/writes through that descriptor.
- Path requests are relative to the canonical root, reject NUL/control
  characters, empty/`.`/`..` components, and overlong paths, and refuse
  intermediate symlink components or non-regular open targets. Intermediate
  directories and the final component are opened with `O_NOFOLLOW`, using
  `openat(2)` relative to the root descriptor; removal walks to the opened
  parent directory with `O_NOFOLLOW | O_DIRECTORY` and uses `unlinkat(2)`
  relative to that descriptor without following a final symbolic link.
  Malformed frames, unexpected descriptors, payloads over the limit, closed
  peers, and worker failures fail closed: the IPC socket is closed and later
  storage operations error instead of falling back to direct file access.
- `SIMPLEX_PRIVSEP` accepts only unset, empty, `0`, or `1`; any other value
  rejects startup. The worker runs with the same UID as the parent, so this
  split reduces reachable operations rather than providing uid isolation.
  Store-log paths recorded under a different non-canonical prefix fail closed
  under the worker and must be migrated or rewritten before enabling it.

The SMP server's queue/message stores, listeners, and resolver remain in one
process. Splitting state stores into independently confined workers would
require a much larger protocol change and is not enabled in this change; the
shared typed sandbox and native spawn/IPC helpers are reusable for a future
reviewed split.

Native OpenBSD validation is still required to verify that the GHC runtime,
TLS, resolver, PostgreSQL/libpq, XFTP web/file paths, the worker's GHC startup
under inherited exec promises, and the parent/worker descriptor lifecycle need
no additional promise or unveiled path. See
[native-validation.md](native-validation.md) for the required checks.
