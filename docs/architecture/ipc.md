# IPC and descriptor passing

`System.OpenBSD.Ipc` is the shared local IPC component used by the
experimental XFTP worker. Its source is part of the pinned
`haskell-openbsd` patch set; `cbits/ipc.c` contains bounded framing,
descriptor validation, deadlines, relative removal and the native spawn
helper. See the [OpenBSD integration](openbsd-integration.md) for the
component pin and the
[privilege-separation architecture](privilege-separation.md) for
lifecycle.

## Frame protocol

A connected `AF_UNIX` `SOCK_STREAM` socket pair carries frames with a
12-byte header and at most 64 KiB of payload:

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | ASCII magic `SXPI` |
| 4 | 1 | Protocol version (`1`) |
| 5 | 1 | Caller-defined message kind (8-bit) |
| 6 | 1 | Flags (`0x01` means exactly one descriptor is attached) |
| 7 | 1 | Reserved, must be zero |
| 8 | 4 | Big-endian unsigned payload length |

The framing layer validates magic, version, flags, reserved byte, payload
limit and descriptor count. It does not assign semantics to kinds. The
worker protocol validates handshake magic `SXFTW1`, ready state, allowed
request kinds and reply schemas in
`Simplex.FileTransfer.Server.Privsep`. Unknown kinds or unexpected reply
payloads invalidate the worker connection.

## Transfer rules

- **Descriptors:** at most one descriptor is attached to a frame, only
  on the first `sendmsg(2)`. The sender retains ownership of its
  descriptor; the kernel duplicates it into the receiver, which owns the
  returned descriptor with `MSG_CMSG_CLOEXEC` and an explicit
  `FD_CLOEXEC`. Both endpoints are created with `SOCK_CLOEXEC`.
- **Ancillary validation:** every receive chunk uses `recvmsg(2)` with a
  control buffer. Any unexpected, duplicate, late, malformed or truncated
  control message is rejected and all delivered descriptors are closed.
  Plain `recv(2)` is not used after the first header fragment.
- **Partial I/O:** header and payload writes and reads loop over short
  counts and retry `EINTR`. Clean EOF at a frame boundary fails with
  `EPIPE`; EOF in the middle of a header or payload fails with `EPROTO`.
  Zero-length sends become `EPIPE`; `MSG_NOSIGNAL` avoids `SIGPIPE`. The
  worker treats only the clean boundary `EPIPE` as a normal peer close.
- **Deadlines:** positive receive and send socket timeouts are
  interpreted as one deadline for the complete frame, not a fresh
  allowance for each partial syscall. After `poll(2)` readiness checks,
  transfer syscalls use `MSG_DONTWAIT` and retry through `poll(2)`, so a
  blocking call cannot extend the deadline. A timeout fails the
  connection with `EAGAIN`/`EWOULDBLOCK`.
- **Ownership in Haskell:** `recvIpcMessage` masks asynchronous
  exceptions while obtaining a descriptor and until the payload copy
  either returns the frame or closes the descriptor on an exception.
  `openWorkerHandle` validates that a returned descriptor is a regular
  file and uses `bracket` before handing it to a `Handle`.

## Worker request vocabulary

The private XFTP protocol uses these fixed message kinds:

| Kind | Direction | Payload | Reply |
| --- | --- | --- | --- |
| `1` (`HELLO`) | parent to worker | `SXFTW1` | `2` (`READY`) `SXFTW1` |
| `10` (`OPEN_READ`) | parent to worker | relative path | `12` (`OPEN_OK`) plus one descriptor, or `255` (`ERROR`) |
| `11` (`OPEN_WRITE`), `17` (`OPEN_RW`), `18` (`OPEN_APPEND`) | parent to worker | relative path | `12` plus one descriptor, or `255` (`ERROR`) |
| `13` (`EXISTS`) | parent to worker | relative path | `14` (`EXISTS_REPLY`) one byte `0`/`1`, or `255` (`ERROR`) |
| `15` (`REMOVE`) | parent to worker | relative path | `16` (`OK`), or `255` (`ERROR`) |

The worker accepts only ASCII relative paths of at most 4,096 bytes with
nonempty components, no `.` or `..`, no control characters and no path
separator traversal. It resolves each component with `openat(2)` and
`O_NOFOLLOW`, opens regular files only (write and create modes use
`0600`), and removes using `unlinkat(2)` relative to the opened parent
directory without following a final symbolic link. `O_NONBLOCK` keeps an
accidental FIFO or special file from blocking the worker before the
regular-file check. Error frames are printable ASCII and at most 512
bytes; an error is a normal frame, while transport or protocol failure is
fatal.

`removeRequest` treats a missing entry as success but propagates other
I/O errors. `existsRequest` treats expected absence, non-regular entries
and symlink or non-directory path components as false and propagates
permission and I/O errors. The parent rejects unexpected kinds,
payloads, descriptors and malformed error frames and marks the worker
unavailable.

## Native spawn helper

`spawnPledged` and `spawnPledgedWithEnv` use a small C helper rather
than running Haskell in the child after `fork`. The helper:

1. Validates the executable, argument and environment strings, a
   nonempty promise set and a descriptor between fd 3 and the bounded
   limit (1,048,576). The descriptor must be open in the parent. The
   build uses `+openbsd80`, so legacy `exec` and `error` promises are
   not in the typed inventory; when those constructors exist without the
   8.0 flag, the helper rejects them.
2. Snapshots the environment in Haskell. `spawnPledged` uses
   `getEnvironment`; callers can pass a minimal list explicitly. The
   helper also bounds argument and environment list sizes and rejects
   embedded NUL bytes.
3. Creates a close-on-exec error pipe, blocks all blockable signals,
   forks, and restores the parent signal mask immediately.
4. In the child, keeps standard streams, installs the inherited IPC
   descriptor at fd 3 without `FD_CLOEXEC`, installs the error pipe at
   fd 4 with `FD_CLOEXEC`, and closes every descriptor above fd 4 with
   `closefrom(5)`. The child applies
   `pledge(NULL, exec_promises)`, then attempts to reset every signal
   from 1 through `NSIG - 1` to default, ignoring failures for signals
   that cannot be changed. It restores an empty signal mask and calls
   `execve`.
5. On successful exec the error pipe closes and the parent returns the
   PID. On setup, pledge or exec failure the child writes the errno
   through fd 4 and exits; the parent reaps the child and throws the
   native `IOException`. The child runs no Haskell code, uses no RTS
   locks or stable pointers, and never invokes callbacks.

```mermaid
sequenceDiagram
    participant P as Parent Haskell
    participant C as Child setup
    participant W as Fresh worker image
    P->>P: Validate arguments, promises, environment and fd
    P->>P: Create close-on-exec error pipe and block signals
    P->>C: fork
    P->>P: Restore parent signal mask and wait for exec status
    C->>C: Install IPC fd 3 without FD_CLOEXEC
    C->>C: Install error pipe fd 4 with FD_CLOEXEC
    C->>C: closefrom(5)
    C->>C: pledge(NULL, exec_promises)
    C->>C: Reset signals 1 through NSIG-1, restore empty mask
    C->>W: execve canonical path with explicit environment
    alt exec succeeds
        W-->>P: fd 4 closes on exec, parent returns PID
        W->>W: Validate fd 3, lock root unveil, drop to final promises, serve
    else setup or exec fails
        C-->>P: Write errno through fd 4 and exit
        P->>P: Reap child and throw IOException
    end
```

The parent retains its own socket endpoint for the session and closes its
copy of the child endpoint after spawning. The new worker image receives
fd 3, validates that it is a socket, and marks it close-on-exec before
serving so a later exec would close it.

## Security, privacy and pending validation

File contents never cross the IPC channel. The worker receives relative
paths and control bytes and returns at most one descriptor per open;
standard streams remain available for diagnostics, and the environment
is limited to locale and time zone variables. The parent and worker
share the service UID, so the boundary restricts direct pathname access
rather than separating identities. See the
[privilege matrix](../security/privilege-matrix.md) and
[threat model](../security/threat-model.md).

There is no `imsg(3)` binding; custom framing remains smaller and avoids
opaque libutil ownership. The stream protocol is serialized by one worker
lock, so a stuck operation can delay queued control requests. The socket
timeout is a frame deadline, not a filesystem-operation cancellation
timer. Native tests are present in the pinned `openbsd-tests` suite and
the lifecycle harness, but current-commit evidence is still required:
exercise partial or trickled frames, ancillary truncation, descriptor
leaks, worker death, concurrent clients and both storage backends on
amd64. The split is experimental; arm64 RTS runs remain pending
non-emulated native evidence. See the
[testing guide](../development/testing.md) for the required matrix and
[compatibility](../development/compatibility.md) for release status.
