# GHC runtime and process boundaries

The pinned upstream Cabal files in `sources/chat.tsv` and
`sources/mq.tsv` compile the shipping executables with GHC 9.14.2 and the
threaded RTS plus `-rtsopts`. The `smp-server` and `xftp-server`
executables also compile the default `-with-rtsopts=-F1.5`;
`simplex-chat` uses `-threaded -rtsopts` without that option. The
privilege-separated worker must not inherit or continue a forked Haskell
runtime. The design uses a fresh `execve` image for every worker and a
small C helper for the fork/exec transition.

## Why a fresh exec

GHC's `forkProcess` copies only the calling thread and is documented as
poorly supported with multiple capabilities. It also acquires scheduler,
GC and runtime locks before `fork` and must rebuild runtime state in the
child. The native `spawnPledged` helper instead:

- calls raw `fork` in C and never returns to Haskell in the child;
- performs only simple descriptor, signal, pledge and exec operations;
- uses no Haskell heap, stable pointers, finalizers, event-manager state,
  callbacks or GC allocation before `execve`;
- starts a fresh GHC runtime, capability set, GC, timer and event manager
  in the worker image after `execve`.

The child blocks all blockable signals before `fork`, so inherited GHC
signal handlers cannot run against copied parent state during setup. The
parent restores its signal mask immediately after `fork`. The child
attempts to reset every signal in the range 1 through `NSIG - 1` to
default, restoring an empty mask immediately before `execve` on the
canonical executable path; failures for signals that cannot be changed
are ignored. Setup, pledge and exec failures travel through a
close-on-exec error pipe, and the parent reaps the failed child
synchronously.

`spawnPledged` passes an explicit environment snapshot; the XFTP worker
receives only `LC_ALL`, `LC_CTYPE`, `LANG` and `TZ` and keeps standard
streams for diagnostics. It inherits the IPC descriptor at fd 3 with
only `FD_CLOEXEC` cleared, relocating it to fd 3 even when standard
streams are closed. The worker marks that descriptor close-on-exec after
startup. The transient setup error pipe is installed at fd 4 and is
close-on-exec. Every descriptor above fd 4 is closed with `closefrom(5)`
after normalization; the error pipe disappears on successful `execve`.
The parent endpoint remains close-on-exec.

## Descriptor and exception rules

Socket receives use `recvmsg(2)` with `MSG_CMSG_CLOEXEC`; every received
descriptor is explicitly marked `FD_CLOEXEC` and closed on any parse or
protocol error. Haskell masks asynchronous exceptions across descriptor
acquisition and ownership transfer, and `bracket` owns handles returned
from the worker. The parent closes both socket endpoints on startup
failure and reaps the child. The worker checks its IPC endpoint is a
socket before opening the store root.

`System.OpenBSD.Ipc` masks asynchronous exceptions and wraps the C
receive call plus descriptor extraction in an uninterruptible mask, then
keeps the returned descriptor protected while copying the payload or
closes it on an exception. The parent's worker requests remain bounded
by whole-frame socket deadlines. This is intentional: a cancelled
Haskell thread must not leak an `SCM_RIGHTS` descriptor.

## Threading and capability limits

The worker's fresh runtime starts under the exec-ceiling promise set
`stdio rpath wpath cpath unix sendfd unveil prot_exec`, locks its unveil
rule for the store root and drops to
`stdio rpath wpath cpath unix sendfd` before the handshake. The parent
runs the same threaded RTS as before. The spawn helper and blocking
frame transfers use `safe` FFI imports and do not assume single-threaded
execution. The lifecycle probe runs the split parent and direct worker
probe with `+RTS -N2`, while the default services use the single-capability
default. Native validation still must confirm no descriptor leaks or
zombie workers and exercise concurrent timers and event-manager activity
on amd64; arm64 remains pending non-emulated native validation.

## Known limits

- `fork` remains a POSIX operation in a multithreaded process. The child
  is constrained to async-signal-safe style operations and never runs
  Haskell or libc allocation paths. Native OpenBSD testing must verify
  the helper under the threaded RTS on amd64; arm64 remains unverified
  pending non-emulated native evidence.
- A worker that fails after `exec` and before the handshake is detected
  by handshake EOF or timeout. A worker that dies while serving marks the
  IPC endpoint failed and refuses further storage operations until the
  service is restarted.
- `execve` runs the installed executable path obtained with
  `getexecpath(3)`. Replacing the on-disk binary while the parent is
  running is an operational edge case; stop and restart services for
  upgrades.
- The worker shares the parent UID. Fresh runtime isolation prevents RTS
  state corruption but does not protect against a compromised parent that
  legitimately requests allowed store operations or uses descriptors it
  already received.
- The code and native tests are present, but current-commit native
  evidence is still required. The historical 2026-12-27 split check
  predates the current spawn, promise and directory hardening; hosted
  arm64 QEMU results are diagnostic only.

See the [IPC specification](ipc.md),
[privilege-separation architecture](privilege-separation.md),
[OpenBSD sandboxing](../security/sandboxing.md),
[privilege matrix](../security/privilege-matrix.md) and
[testing guide](../development/testing.md).
