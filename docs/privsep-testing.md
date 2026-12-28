# Privilege-separation testing

No static check proves syscall confinement or descriptor ownership. The
repository combines fast static checks, OpenBSD unit tests and a
destructive installed-package lifecycle test. All native runs belong on
disposable OpenBSD guests; the tests never run on a developer workstation.

## Haskell binding suite

The pinned `openbsd` package suite, built with `+openbsd80`, includes
native and pure tests in `test/Spec.hs`:

- socket-pair close-on-exec checking;
- zero-length, maximum-payload and oversized frame validation;
- clean frame-boundary EOF, negative descriptor rejection and closed-peer
  send failure;
- descriptor passing, receiver ownership and `FD_CLOEXEC` preservation;
- malformed magic, version, flags, reserved byte, oversized and truncated
  frames failing closed;
- `unlinkAt` relative removal, final-symlink protection and invalid names;
- promise-name serialization and rejection;
- native `spawnPledged` execution, exec-promise enforcement, rejected
  invalid descriptors/arguments/environments/promises, synchronous setup
  errors and spawning with standard descriptors closed.

Run the complete suite as root inside an isolated OpenBSD guest through
the normal manual workflow. The runner prints `OpenBSD cases: N`; report
validation requires all registered cases to pass with no skips. Native
tests that use `forkProcess` remain separate from the production C
fork/exec helper.

## Static checks

`STRICT_TOOLS=1 sh scripts/check-static.sh` validates documentation,
manifests, patch safety, script tests and repository diffs. The static
suite checks:

- mirrored patch groups are identical and exact replay is required;
- failed worker/protocol tests require nonzero worker exit for oversized
  and truncated frames, while clean EOF exits normally;
- parent and worker promise strings match the least-privilege matrix;
- server source paths are exact configuration files and writable rules
  cannot overlap read-only credentials;
- no `exec`, `error`, `proc`, `id`, `chown` or `prot_exec` is present in
  serving promise sets;
- `SIMPLEX_PRIVSEP` documentation and `haskell-openbsd` provenance stay
  synchronized.

## Installed-package lifecycle

`scripts/test-packages.sh` runs as root in a fresh OpenBSD guest in
routing domain 99. It installs the signed or diagnostic package, creates
disposable `_simplexsmp`, `_simplexxftp` and client accounts, initializes
both relays, and probes:

1. SMP and direct XFTP process count, UID, routing domain, `p/U` state
   flags, exact pledge sets and removal of temporary service processes.
2. PostgreSQL connection rejection for service files, invalid ports and
   traversal socket hosts; default services work with the dedicated
   roles and a disposable socket-only cluster.
3. XFTP configuration rejection for invalid `SIMPLEX_PRIVSEP`, store
   overlap, symlinked store roots, unsafe store mode and wrong store
   ownership.
4. The installed worker directly over a private socket pair: handshake,
   nested lookup, invalid paths, symlink handling, removal, clean EOF
   exit and rejection of oversized or truncated frames (with nonzero
   worker exit on protocol failure).
5. The default service lifecycle, restart, local message persistence and
   file transfer, followed by the experimental split service with one
   parent and one worker child. The client repeats a send and receive
   while the worker owns the store, verifying the write/digest/read path,
   and the harness checks orderly `SIGTERM` exit, worker reaping and
   process cleanup. The split parent and direct worker probe run with
   `+RTS -N2`, while the default rc.d services exercise the
   single-capability default.
6. Package installation, ownership, linkage, SQLCipher plaintext header
   rejection and removal checks.

## Required native matrix

Record each result against the same commit, architecture and backend:

| Scope | Required observation |
| --- | --- |
| amd64, stable and current, both backends | Required. The complete openbsd unit suite, package lifecycle and upstream suites pass. |
| arm64, stable and current, both backends | Pending native infrastructure and workflow provenance. Only non-emulated validation on an authorized host is publishable; QEMU runs are diagnostic and are not release evidence. |
| Split XFTP | Worker opens/creates/reads/removes files, streams uploads and downloads, rejects malformed frames, exits nonzero on protocol failure, is reaped on shutdown and never falls back to direct access. |
| Path isolation | Negative probes show the parent cannot open the store root after sandbox, while the worker can only access its canonical root. |
| Authentication and environment | Worker environment is minimal; stdio behavior is as documented; set-ID execution and unsafe store ownership/mode are rejected. |
| PostgreSQL | Unix-socket peer and TCP/TLS/passfile cases work with explicit paths; service files and malformed settings abort startup. |
| RTS | The lifecycle probe covers the default single-capability services and `-N2` for the split parent and direct worker. Also run concurrent connection load, cancellation/timeouts and controlled resource limits; check for zombie workers, descriptor leaks and RTS runtime initialization under initial promises. |
| Recovery and failure | Interrupted uploads, expiry, delete/block, worker death during idle and active requests, full disk and permission failures are tested and the observed policy is documented. |

Process flags alone cannot enumerate unveiled paths. Use `ktrace(1)` or
equivalent native tracing on a disposable guest, together with positive
and negative filesystem probes, before claiming exact path coverage.
Update this guide and the validation record with actual results; do not
infer native behavior from static checks.
