# GHC runtime and process boundaries

The packaged executables use GHC 9.14.2 with the threaded RTS and
`-rtsopts`; the SMP and XFTP server executables also compile the default
`-with-rtsopts=-F1.5`. The privilege-separated worker must not inherit or
continue a forked Haskell runtime. The design uses a fresh `execve` image
for every worker and a small C helper for the fork/exec transition.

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
signal handlers cannot run against copied parent state during the setup
window. The parent restores its signal mask immediately after `fork`.
The child resets signal dispositions to default, restores an empty mask
and executes the canonical executable path immediately before `execve`.
The helper communicates setup/pledge/exec failure through a close-on-exec
error pipe and reaps the failed child synchronously.

`spawnPledged` passes an explicit environment snapshot; the XFTP worker
receives only locale/time-zone variables and keeps stdio for diagnostics.
It inherits the IPC descriptor at fd 3 with only `FD_CLOEXEC` cleared
(relocated to fd 3 even when stdio is closed), marks that descriptor
close-on-exec after startup and receives the setup error pipe at fd 4. Every descriptor above fd 4
is closed with `closefrom(5)` after normalization; the error pipe is
close-on-exec and disappears on successful `execve`. The parent endpoint
remains close-on-exec.

## Descriptor and exception rules

Socket receives use `recvmsg(2)` with `MSG_CMSG_CLOEXEC`, and every
received descriptor is explicitly marked `FD_CLOEXEC` and closed on any
parse or protocol error. Haskell masks asynchronous exceptions across
descriptor acquisition and ownership transfer; `bracket` owns handles
returned from the worker. The parent closes both socket endpoints on
startup failure and reaps the child; the worker's IPC endpoint is checked
to be a socket before the worker opens its root.

`System.OpenBSD.Ipc` marks the C receive call and descriptor extraction
uninterruptible and keeps the returned descriptor protected until either
the payload copy completes or an exception closes it. The parent's
worker requests remain bounded by whole-frame socket deadlines. This is
intentional: a cancelled Haskell thread must not leak an SCM_RIGHTS
descriptor.

## Threading and capability limits

The worker's fresh runtime starts under the initial exec promises
(`stdio rpath wpath cpath unix sendfd unveil prot_exec`), locks its
unveil view and drops to `stdio rpath wpath cpath unix sendfd`. The
parent runs the same threaded RTS as before; the helper uses a `safe`
FFI import for blocking/native calls and does not assume single-threaded
execution. The lifecycle probe runs the split parent and direct worker
probe with `+RTS -N2`, while the default services use the single-capability
default. Native validation still must confirm no descriptor leaks or
zombie workers and exercise concurrent timers and event-manager activity
on amd64; arm64 remains pending until non-emulated native validation is
available.

## Known limits

- `fork` remains a POSIX operation in a multithreaded process; the child
  is constrained to async-signal-safe style operations and never runs
  Haskell or libc allocation paths. Native OpenBSD testing must verify
  the helper under the threaded RTS on amd64; arm64 remains unverified
  pending non-emulated native evidence.
- A worker that fails after exec and before handshake is detected by
  handshake EOF/timeout; a worker that dies while serving marks the IPC
  endpoint failed and refuses further storage operations until the
  service is restarted.
- `execve` runs the installed executable path obtained with
  `getexecpath(3)`. Replacing the on-disk binary while the parent is
  running is an operational edge case; stop and restart services for
  upgrades.
- The worker shares the parent UID. Fresh runtime isolation prevents RTS
  state corruption but does not protect against a compromised parent that
  legitimately requests allowed store operations.
