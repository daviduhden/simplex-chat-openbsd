# IPC and descriptor passing

`System.OpenBSD.Ipc` is the shared local IPC component used by the
experimental XFTP worker. Its source is part of the pinned
`haskell-openbsd` patch set; `cbits/ipc.c` contains only bounded framing,
descriptor validation, timeouts, relative removal and the native spawn
helper.

## Frame protocol

A connected `AF_UNIX` `SOCK_STREAM` socket pair carries frames containing
a 12-byte header and at most 64 KiB of payload:

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | ASCII magic `SXPI` |
| 4 | 1 | Protocol version (`1`) |
| 5 | 1 | Caller-defined message kind (8-bit) |
| 6 | 1 | Flags (`0x01` means exactly one descriptor is attached) |
| 7 | 1 | Reserved, must be zero |
| 8 | 4 | Big-endian unsigned payload length |

The framing layer validates magic, version, flags, reserved byte, payload
limit and descriptor count. It does not assign semantics to kinds:
the worker protocol validates the handshake magic `SXFTW1`, the ready
state, allowed request kinds and reply schemas in
`Simplex.FileTransfer.Server.Privsep`. Unknown kinds or unexpected reply
payloads invalidate the worker connection.

## Transfer rules

- **Descriptors:** at most one descriptor is attached to a frame, only on
  the first `sendmsg(2)`. The sender retains ownership of its descriptor;
  the kernel duplicates it into the receiver, which owns the returned
  descriptor with `MSG_CMSG_CLOEXEC` and an explicit `FD_CLOEXEC`. Both
  endpoints are created with `SOCK_CLOEXEC`.
- **Ancillary validation:** every receive chunk uses `recvmsg(2)` with a
  control buffer. Any unexpected, duplicate, late, malformed or truncated
  control message is rejected and all delivered descriptors are closed.
  Plain `recv(2)` is not used after the first header fragment.
- **Partial I/O:** header and payload writes/reads loop over short counts
  and retry `EINTR`; clean EOF at a frame boundary fails with `EPIPE`,
  while EOF in the middle of a header or payload fails with `EPROTO`.
  Zero-length sends become `EPIPE`; `MSG_NOSIGNAL` avoids `SIGPIPE`. The
  worker treats only the clean boundary `EPIPE` as a normal peer close.
- **Deadlines:** positive receive/send socket timeouts are interpreted as
  one deadline for the complete frame, not a fresh allowance for every
  partial syscall. After `poll(2)` readiness checks, transfer syscalls use
  `MSG_DONTWAIT` and retry through `poll(2)` so a blocking call cannot
  extend the deadline. A timeout fails the connection with
  `EAGAIN`/`EWOULDBLOCK`.
- **Ownership in Haskell:** `recvIpcMessage` masks asynchronous exceptions
  while the C call obtains a descriptor and until the payload copy either
  returns the frame or closes the descriptor on an exception. `openWorkerHandle`
  validates that a returned descriptor is a regular file and uses
  `bracket` before handing it to a `Handle`.

## Worker request vocabulary

The private XFTP protocol uses these fixed message kinds:

| Kind | Direction | Payload | Reply |
| --- | --- | --- | --- |
| `1` (`HELLO`) | parent to worker | `SXFTW1` | `2` (`READY`) `SXFTW1` |
| `10` (`OPEN_READ`) | parent to worker | relative path | `12` (`OPEN_OK`) plus one descriptor, or `255` (`ERROR`) |
| `11` (`OPEN_WRITE`), `17` (`OPEN_RW`), `18` (`OPEN_APPEND`) | parent to worker | relative path | `12` plus one descriptor, or `255` |
| `13` (`EXISTS`) | parent to worker | relative path | `14` (`EXISTS_REPLY`) one byte `0`/`1`, or `255` |
| `15` (`REMOVE`) | parent to worker | relative path | `16` (`OK`), or `255` |

The worker accepts only ASCII relative paths with nonempty components,
no `.`/`..`, no control characters and no path separator traversal. It
resolves each component with `openat(2)` and `O_NOFOLLOW`, opens regular
files only (write/create modes use `0600`), and removes using
`unlinkat(2)` relative to the opened parent directory. `O_NONBLOCK` keeps
an accidental FIFO or special file from blocking the worker before the
regular-file check. Error frames are printable ASCII and at most 512
bytes; an error is a normal frame, while transport or protocol failure
is fatal.

`removeRequest` treats a missing entry as success but propagates other
I/O errors. `existsRequest` treats expected absence, non-regular entries
and symlink or non-directory path components as false and propagates
permission/I/O errors. The parent rejects unexpected kinds, payloads,
descriptors and malformed error frames and marks the worker unavailable.

## Native spawn helper

`spawnPledged`/`spawnPledgedWithEnv` use a small C helper rather than a
Haskell child after `fork`:

1. Validate the executable, argument and environment strings, a nonempty
   promise set without `exec`/`error` (where those constructors exist
   without the 8.0 flag), and a descriptor between fd 3 and the bounded
   limit (1,048,576). The descriptor must be open in the parent.
2. Snapshot the environment in Haskell; `spawnPledged` uses
   `getEnvironment`, while callers can supply a minimal list explicitly.
3. Create a close-on-exec error pipe, block all blockable signals, fork,
   and restore the parent signal mask immediately.
4. In the child, keep stdio, install the inherited IPC descriptor at
   fd 3, install the error pipe at fd 4, close every descriptor above
   fd 4, clear only `FD_CLOEXEC` on fd 3, mark fd 4 close-on-exec, apply
   `pledge(NULL, exec_promises)`, reset caught signal dispositions to
   default, restore an empty signal mask and call `execve`.
5. On successful exec the error pipe closes and the parent returns the
   PID. On setup/pledge/exec failure the child writes the errno through
   the error pipe; the parent reaps the child and throws the native
   `IOException`. The child runs no Haskell code, uses no RTS locks or
   stable pointers, and never invokes callbacks.

The new image receives fd 3, validates that it is a socket, and marks it
close-on-exec before serving so a later exec would close it. The parent
retains its own socket endpoint for the session and closes its copy of
the child endpoint after spawning. The child setup closes unrelated
descriptors above fd 4 with `closefrom(5)`.

## Limits and pending validation

There is no `imsg(3)` binding; custom framing remains smaller and avoids
opaque libutil ownership. The stream protocol is serialized by one worker
lock, so a stuck operation can delay queued control requests. The socket
timeout is a frame deadline, not a filesystem-operation cancellation
timer. Native tests must still exercise partial/trickled frames,
ancillary truncation, descriptor leaks, worker death, concurrent
clients, and both backends on amd64; arm64 RTS runs remain pending
non-emulated native evidence, as listed in
[privilege-separation testing](privsep-testing.md).
