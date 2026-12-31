# Privilege separation architecture

The supplied `rc.d` scripts start SMP and XFTP under separate service
accounts. Each server applies its own OpenBSD pledge and unveil policy
during `start`. **The default XFTP service accesses the file store
directly.** The optional `SIMPLEX_PRIVSEP=1` worker is experimental,
opt-in and fail-closed; it adds a second process under the same XFTP
account as a pathname and descriptor boundary, not a separate Unix
identity.

See the [IPC specification](ipc.md),
[OpenBSD sandboxing](../security/sandboxing.md),
[pledge policy](../security/pledge.md),
[unveil policy](../security/unveil.md),
[privilege matrix](../security/privilege-matrix.md),
[GHC runtime boundary](ghc-runtime.md) and
[testing guide](../development/testing.md).

## Process hierarchy

```mermaid
flowchart TD
    Caller["Caller account"] --> Chat["simplex-chat: one process"]
    Admin["Caller: init, cert, delete, database"] -->|"outside serving sandbox"| Cfg["Configuration, certificates and database state"]
    SMPAcct["_simplexsmp"] --> SMP["smp-server: one process"]
    XFTUser["_simplexxftp"] --> Direct["xftp-server direct: default one process"]
    XFTUser -->|"SIMPLEX_PRIVSEP=1"| Parent["xftp-server split parent"]
    Parent -->|"private socket pair, inherited fd 3"| Worker["xftp-server --privsep-file-worker"]
    Direct --> Store["Canonical file-store root"]
    Worker -->|"openat, descriptor per open"| Store
    Parent -.->|"store root withheld from unveil; receives descriptors only"| Store
```

| Program or process | Processes | Responsibility |
| --- | --- | --- |
| `simplex-chat` | One | Interactive terminal, profile and agent databases, attachments, archives, SOCKS/DNS and relay connections under the caller's account. |
| `smp-server` | One | Listeners, protocol and connections, in-memory stores, store logs, optional PostgreSQL, optional web, proxy, control and NAMES resolver. |
| `xftp-server` default | One | Listeners, TLS, metadata, optional PostgreSQL, web pages and direct file-store access under `_simplexxftp`. |
| `xftp-server` split parent | One parent, one worker | Parent: listeners, TLS, metadata, PostgreSQL, web and file-stream I/O. Worker: relative file-store open, existence check and removal under the canonical root. |

Both split roles share the `_simplexxftp` UID. The split is therefore a
pathname, descriptor and promise boundary rather than a Unix identity
boundary. A compromised parent can still ask the worker for any
operation permitted under the store root or use descriptors already
returned to it. The split is opt-in and remains separate from the
default service definition.

## XFTP split lifecycle

1. The XFTP `start` path reads and validates the INI before confinement.
   `SIMPLEX_PRIVSEP=1` enables the split; unset, empty and `0` select
   direct access, and other values abort startup. The default `rc.d`
   service leaves it unset.
2. Path preparation rejects set-ID execution and rule syntax errors
   before creating directories. For split mode the store root must be
   absolute, canonical, not `/`, free of `..` and symlink traversal,
   owned by the effective service user, and have no group, other or
   set-ID permission bits; `0700` is recommended when it is created. It
   must not overlap any other unveiled path. Isolation is checked before
   and after directory preparation, and the root is validated before and
   after directory creation.
3. The parent creates a close-on-exec Unix socket pair, installs
   whole-frame send and receive deadlines on its endpoint, locates its
   canonical executable with `getExecPath`, and starts a fresh worker
   through the native `spawnPledgedWithEnv` helper. The worker receives a
   filtered environment (`LC_ALL`, `LC_CTYPE`, `LANG`, `TZ`), standard
   streams and the IPC endpoint normalized to fd 3.
4. Before `fork` the native helper blocks all blockable signals; the
   parent restores its mask immediately afterward. In the child, the IPC
   descriptor is installed at fd 3 with `FD_CLOEXEC` cleared, the
   transient setup error pipe is installed at fd 4 with `FD_CLOEXEC`,
   and every descriptor above fd 4 is closed with `closefrom(5)`. The
   child then calls `pledge(NULL, exec_promises)` for
   `stdio rpath wpath cpath unix sendfd unveil prot_exec`, attempts to
   reset signals 1 through `NSIG - 1` to default, restores an empty
   signal mask and calls `execve`. No Haskell runtime state is copied
   into the child. Setup, pledge or exec failure is reported through the
   error pipe and the failed child is reaped synchronously.
5. The new worker image recognizes `--privsep-file-worker` before
   logging or configuration initialization. It validates the canonical
   store root, sets its process title, validates that fd 3 is a socket
   and marks it close-on-exec, validates root ownership and mode, opens
   the root with `O_DIRECTORY` and `O_NOFOLLOW` with close-on-exec,
   revalidates the opened descriptor, locks a single `unveil(2)` rule
   for the root and drops to
   `stdio rpath wpath cpath unix sendfd`. It then performs the fixed
   handshake and serves relative file operations.
6. The parent closes its copy of the child endpoint, performs the fixed
   `SXFTW1` handshake and validates peer frames. It then applies its own
   serving policy with `unix` and `recvfd` (it never sends descriptors)
   and withholds the store root from its unveil list. File contents never
   cross the IPC channel: successful opens return one regular-file
   descriptor with `FD_CLOEXEC`; the parent streams directly on it.
7. On `SIGINT` or `SIGTERM`, the parent server performs orderly
   shutdown: XFTP closes its file store metadata and saves statistics
   before the outer cleanup closes the parent endpoint and waits for the
   worker with a bounded nonblocking reap loop and failing closed if the
   helper still cannot be reaped without requesting a kill promise. If
   the parent dies from an uncatchable signal, the kernel closes its
   endpoint and the worker exits on EOF. Clean EOF exits normally;
   malformed frames, protocol violations, confinement failures or
   unexpected descriptors exit with a failure status. Any transport error marks the worker unavailable,
   and further storage operations fail closed until service restart.

The implementation snapshots the environment before the native fork,
keeps signal-mask handling in C, and relies on `execve` to give the
worker a fresh GHC RTS, GC, capability set, timer and event manager. See
the [GHC runtime notes](ghc-runtime.md) and
[IPC rules](ipc.md).

## SMP and Chat decisions

SMP's queue and message state is primarily in-memory STM and is touched
on nearly every protocol command; PostgreSQL operations are synchronous
database calls. A second process would require an RPC protocol for
queues, messages, subscriptions, services, reports, stats, proxying,
control commands and shutdown snapshots, while both processes would still
share the `_simplexsmp` UID. The effective security gain is much smaller
than for XFTP's user-controlled bulk file store. SMP therefore keeps one
unprivileged process and gets least-privilege guarantees from exact
configuration and credential unveil rules, writable/read-only overlap
rejection, no `exec`/`error`/`proc`/`prot_exec` promises, and orderly
`SIGINT`/`SIGTERM` shutdown that persists messages, notifications and
statistics. The NAMES resolver, web listener and control port remain
optional features; enable only those configured for the deployment.

Chat is an interactive client under the caller's account. It needs a
terminal, profile databases, user-selected attachment and download paths,
exports, archives, Tor/SOCKS and runtime `--files-folder`/`--temp-folder`
paths plus plugin and remote paths. A fixed-root daemon-style split
would break legitimate client operations or require a broad file broker
with no separate Unix identity behind it. Chat still links the shared
`openbsd` library as part of the project build, but does not force server
process separation. Operators must use a private profile directory,
`umask 077`, restricted file locations and separate relay accounts as
documented in the [Chat guide](../administration/simplex-chat.md) and
[service guide](../administration/services.md).

## Failure and resource policy

- Startup rejects invalid configuration, unsafe paths, missing or unsafe
  store ownership or mode, invalid PostgreSQL settings, set-ID execution
  and confinement failures. A failed confinement never falls back to an
  unconfined service.
- Worker transport operations are serialized by one lock. This bounds
  concurrent control requests but can queue waiter threads behind a slow
  request. Large file transfers use streamed descriptors outside the lock
  so they do not block control IPC.
- A stalled worker is bounded by the whole-frame socket timeout in the
  parent. A worker that dies leaves the parent serving metadata until a
  file operation fails; recovery requires restarting the service.
- Existing upstream upload behavior writes the final per-file path
  directly and relies on metadata and quota accounting; expiry and
  removal errors are logged. Native recovery, quota and concurrent
  same-sender upload tests remain required before treating the split as
  production-ready.
- No auxiliary executable is installed. The worker is the installed
  `xftp-server` re-executed through its private entry point;
  `/usr/local/libexec` is unnecessary and the binary remains owned by
  `root`.
- The split is experimental. The historical 2026-12-27 evidence predates
  the current exact promise checks, IPC rejection probes and directory
  validation changes. Native tests are present, but current-commit
  evidence is required on amd64; arm64 remains pending non-emulated
  native validation. See the
  [privilege matrix](../security/privilege-matrix.md) and
  [testing guide](../development/testing.md).
