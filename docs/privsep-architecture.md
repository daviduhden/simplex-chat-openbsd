# Privilege-separation architecture

## Runtime roles

The packaged programs keep responsibility boundaries small without adding
a privileged supervisor:

| Program | Processes | Responsibility |
| --- | --- | --- |
| `simplex-chat` | One | Interactive terminal, profile and agent databases, attachments, archives, SOCKS/DNS and relay connections under the caller's account. |
| `smp-server` | One | Listeners, protocol and connection handling, in-memory stores, store logs, optional PostgreSQL, optional web and NAMES resolver. |
| `xftp-server` default | One | Listeners, metadata and direct file-store access under `_simplexxftp`. |
| `xftp-server` with `SIMPLEX_PRIVSEP=1` | Two | Parent: listeners, TLS, metadata, PostgreSQL, web and file-stream I/O. Worker: only relative file-store open, existence and removal operations under the canonical store root. |

The service scripts run SMP and XFTP as their dedicated unprivileged
accounts. The experimental XFTP parent and worker share the same account
and UID; the split is a pathname/descriptor/promise boundary, not a Unix
identity boundary. A compromised parent can still ask the worker for any
operation permitted under the store root or use descriptors already
returned to it. The split is therefore opt-in and remains separate from
the default service definition.

## XFTP split lifecycle

1. The XFTP `start` path reads and validates the INI before confinement.
   `SIMPLEX_PRIVSEP=1` enables the split; unset, empty and `0` select
   direct access, and other values abort startup.
2. The store root must be absolute, canonical, not `/`, free of `..` and
   symlink traversal, owned by the effective service user, and have no
   group, other or set-ID permission bits. It must not overlap any other
   unveiled path. The root is validated before and after directory
   preparation.
3. The parent creates a close-on-exec Unix socket pair, installs a send
   timeout and a receive timeout on its endpoint, locates its canonical
   executable with `getExecPath`, and starts a fresh worker through the
   native `spawnPledged` helper. The worker receives only a filtered
   environment (`LC_ALL`, `LC_CTYPE`, `LANG`, `TZ`), standard streams and
   the IPC endpoint normalized to fd 3.
4. The child blocks signals before `fork`, installs the IPC descriptor
   at fd 3, closes every other descriptor above stdio, clears its
   close-on-exec bit, resets signal dispositions, applies the worker's
   initial exec promises, restores an empty signal mask and calls
   `execve`. No Haskell runtime state is copied into the child. Setup or
   exec failure is reported through a close-on-exec error pipe and the
   failed child is reaped.
5. The new worker image recognizes `--privsep-file-worker` before
   logging or configuration initialization. It validates the canonical
   store root and socket descriptor, opens the root with
   `O_DIRECTORY | O_NOFOLLOW`, checks its directory owner and private
   mode, locks a single `unveil(2)` rule for the root and drops to
   `stdio rpath wpath cpath unix sendfd`.
6. The parent closes its copy of the child endpoint, performs a fixed
   magic/version handshake and validates peer frames. It then applies
   its own serving policy with `unix` and `recvfd` (it never sends file
   descriptors) and withholds the store root from its unveil list. File
   contents never cross the IPC channel: successful opens return one
   regular-file descriptor with `FD_CLOEXEC`; the parent streams
   directly on it.
7. A server shutdown, orderly `SIGINT`/`SIGTERM` handling or startup
   exception closes the parent endpoint and waits for the worker with a
   bounded nonblocking reap loop. If the parent process dies from an
   uncatchable signal, the kernel closes its endpoint and the worker
   exits on EOF. A clean EOF exits normally; a malformed
   frame, protocol violation, confinement failure or unexpected
   descriptor exits the worker with a failure status. The parent marks
   the worker unavailable on any transport error. Once
   `SIMPLEX_PRIVSEP=1` is selected, missing or failed workers are hard
   errors; direct file access is never used as a fallback.

The implementation deliberately snapshots the environment before the
native fork, keeps the process-group/session and signal mask contract in
C, and relies on `execve` to give the worker a fresh GHC RTS, GC,
capability set, timer and event manager. See [the GHC runtime
notes](ghc-runtime.md) for the fork/exec rationale.

## SMP and Chat decisions

SMP's queue and message state is primarily in-memory STM and is touched
on nearly every protocol command; PostgreSQL operations are synchronous
database calls. A second process would require an RPC protocol for
queues, messages, subscriptions, services, reports, stats, proxying,
control commands and shutdown snapshots, while both processes would
still share the `_simplexsmp` UID. The effective security gain is much
smaller than for XFTP's user-controlled bulk file store. SMP therefore
keeps one unprivileged process and gets its least-privilege guarantees
from exact configuration/credential unveil rules, writable/read-only
overlap rejection, no `exec`/`error`/`proc`/`prot_exec` promises, and
orderly SIGINT/SIGTERM shutdown that persists messages and statistics.
The NAMES resolver, web listener and control port remain optional
features; enable only the ones configured for the deployment.

Chat is an interactive client under the caller's account. It needs a
terminal, profile databases, user-selected attachment/download paths,
exports, archives, Tor/SOCKS and runtime `--files-folder`/`--temp-folder`
and plugin/remote paths. A fixed-root daemon-style split would either
break legitimate client operations or require a broad file broker with
no separate Unix identity behind it. The shared `openbsd` dependency and
project build still include the hardened library used by both server
variants, but Chat does not force server process separation; operators
must use a private profile directory, `umask 077`, restricted file
locations and separate relay accounts as documented in the
[Chat guide](simplex-chat.md) and [services guide](services.md).

## Failure and resource policy

- Startup rejects invalid configuration, unsafe paths, missing or unsafe
  store ownership/mode, invalid PostgreSQL connection settings, set-ID
  execution and confinement failures. A failed confinement never falls
  back to an unconfined service.
- Worker transport operations are serialized by one lock. This bounds
  the number of concurrent control requests but can queue waiter threads
  behind a slow request; large file transfers use streamed descriptors
  outside the lock so they do not block control IPC.
- A stalled worker is bounded by the whole-frame socket timeout in the
  parent. A worker that dies leaves the parent serving metadata until a
  file operation fails; recovery requires restarting the service.
- Existing upstream upload quirk: uploads write the final per-file path
  directly and rely on metadata/quota accounting; expiry/removal errors
  are logged. Native recovery, quota and concurrent same-sender upload
  tests remain required before treating the split as production-ready.
- No auxiliary executable is installed. The worker is the installed
  `xftp-server` re-executed through its private entry point; `/usr/local/libexec`
  is unnecessary and the binary remains owned by `root`.
