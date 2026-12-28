# Pledge policy

`pledge(2)` restricts the system operations a process may make after the
call. Server start paths apply a fail-closed typed policy through the
pinned `haskell-openbsd` bindings with `+openbsd80`. The policy covers
SMP, direct XFTP and the experimental XFTP split parent and worker; Chat
and administrative commands run outside this server policy. See
[sandboxing](sandboxing.md), [unveil policy](unveil.md),
[privilege matrix](privilege-matrix.md) and
[testing](../development/testing.md).

## Forbidden promises and rules

No confined role ever requests `exec`, `error`, `proc`, `id`, `getpw`,
`chown`, `dpath`, `fattr` or `flock`. The `+openbsd80` flag removes the
legacy `exec` and `error` promises from the typed inventory entirely.
This is enforced by source review and static checks.

- `exec` and `error` are never added. `error` would make pledge
  violations return `ENOSYS` instead of terminating, weakening the
  fail-closed guarantee. `exec` is unnecessary after startup because the
  worker image is created once by the native helper before it runs.
- `proc` is not needed: OpenBSD permits `__tfork(2)` under `stdio`, so
  GHC capability threads work without process-control authority. `id`
  and `getpw` are unnecessary because service accounts are selected by
  `rc.d` at launch and no privilege drop occurs after start. `chown`,
  `dpath`, `fattr` and `flock` are not needed by the serving paths.
- `prot_exec` is transient and belongs only to the worker's exec ceiling.
  It covers the dynamic loader for the freshly executed worker image and
  is dropped before the handshake completes. It never appears in a
  serving promise set.
- `unveil` is present only in the initial set. Once rules are installed
  and locked irreversibly, the process reduces to the final serving set
  without `unveil`.
- `recvfd` and `sendfd` are split asymmetrically: the XFTP split parent
  receives descriptors with `recvfd` and never sends one; the worker
  sends descriptors with `sendfd` and has no `recvfd`.

## Promise inventory

| Role | Initial promises or exec ceiling | Final serving promises |
| --- | --- | --- |
| SMP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP direct | `stdio rpath wpath cpath inet dns unveil` | `stdio rpath wpath cpath inet dns` |
| XFTP split parent | `stdio rpath wpath cpath inet dns unix recvfd unveil` | `stdio rpath wpath cpath inet dns unix recvfd` |
| XFTP worker | `stdio rpath wpath cpath unix sendfd unveil prot_exec` (exec ceiling) | `stdio rpath wpath cpath unix sendfd` |
| `simplex-chat` | none | none |
| Administrative commands | none | none |

For SMP or direct XFTP with a PostgreSQL Unix socket, add `unix` to
both the initial and final sets. The split parent already has `unix` for
worker IPC. PostgreSQL path rules are separate unveil entries and do not
add other promises.

The network servers call `sandboxServerWith` with the initial set
including `unveil`, install and lock every rule, then call `pledge` with
the final set. The worker's exec ceiling is passed to `spawnPledged` and
installed as the child's exec promises before `execve`; the fresh image
starts with that ceiling, validates its root, locks its single unveil
rule and calls `pledge` with the final set. The helper applies
`pledge(NULL, exec_promises)` in the child before resetting signals,
unblocking them and executing the installed binary.

## Console, stdio and shutdown lifecycle

`stdio` is required for standard input/output/error, memory management,
timers, the GHC runtime and threads; it also keeps diagnostics available
on standard streams. The worker retains standard streams and a filtered
locale/time-zone environment for diagnostics. The refusal to grant
`error` means a policy violation terminates the process rather than
returning a recoverable error and continuing with reduced guarantees.
Logging and certificate diagnostics do not justify adding `proc`, `id`,
`getpw` or `error`. Administrative commands such as `cert` run outside
the serving policy and invoke `/usr/bin/openssl` with the caller's
normal environment.

SMP and XFTP install `SIGINT` and `SIGTERM` handlers through
`System.Posix.Signals.installHandler` using a catch handler that sets a
stop flag. On receipt, SMP stops accepting work and its `stopServer`
path saves messages, notification state and statistics before closing
stores. XFTP `stopServer` closes file-store metadata and saves server
statistics; outer cleanup then stops and reaps an active worker. See
[service administration](../administration/services.md).

Before `fork`, the native spawn helper blocks all blockable signals and
the parent restores its mask immediately. In the child, after installing
fd 3 and fd 4, closing higher descriptors and applying the exec promise
ceiling, the helper attempts to reset every signal from 1 through
`NSIG - 1` to default, ignoring failures for signals that cannot be
changed, then restores an empty mask before `execve`. This prevents
inherited GHC signal handlers from running against copied parent state.
See [IPC](../architecture/ipc.md) and the
[GHC runtime notes](../architecture/ghc-runtime.md).

## W^X and linker context

The private toolchain builds GHC and its RTS with the documented OpenBSD
linker and code-generation flags: `-Wl,--no-execute-only`,
`-Wl,-z,nobtcfi`, `-Qunused-arguments` and `-fno-ret-protector` for RTS C
objects. It does not use `-z wxneeded`, `-fno-pie` or a TLS validation
override. The worker's transient `prot_exec` covers the loader for the
freshly executed image and is dropped before serving. Executable layout,
PIE, writable executable segments and runtime ASLR still require manual
inspection on the target host; the automated suite does not validate
them. See the [toolchain guide](../building/toolchain.md) and
[threat model](threat-model.md).

## PostgreSQL Unix sockets

When the parsed PostgreSQL settings select a Unix socket directory, the
policy adds the `unix` promise to the initial and final SMP or direct
XFTP sets. The exact `.s.PGSQL.PORT` socket file is unveiled with
write permission; service files and malformed ports or socket hosts are
rejected at startup. Home-relative libpq defaults are not unveiled and
fail closed. See [unveil policy](unveil.md) and
[service administration](../administration/storage.md).

## Validation status

| Area | Status | Required evidence |
| --- | --- | --- |
| Server base and database promise sets | `implemented`; `static-only` checks cover forbidden promise omission and exact configuration paths; lifecycle `native-test-present` | Full amd64 run on the current commit, both channels and backends, checking exact process flags. Historical 2026-12-27 checks predate exact current promise comparisons. |
| Split parent and worker promise sets | `experimental` and `implemented`; lifecycle and binding suite tests present | Current-commit amd64 run including split upload/download, malformed frames, `+RTS -N2`, shutdown and reaping; arm64 requires non-emulated native evidence. |
| Signal, descriptor and exec ordering | `implemented`; static review and native spawn tests present | Current-commit `openbsd-tests` run plus lifecycle worker probes; verify no descriptor leaks or zombie workers. |

See the [privilege matrix](privilege-matrix.md) for per-process rows and
the [testing guide](../development/testing.md) for the full matrix.
Static checks do not prove native confinement.
