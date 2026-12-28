---
name: simplex-confinement
description: Review OpenBSD pledge, unveil, haskell-openbsd, service privileges and XFTP worker IPC.
---

# Confinement

Preserve fail-closed confinement. Start with `docs/privilege-separation.md`,
the implementation guides `docs/privsep-architecture.md`,
`docs/privsep-ipc.md`, `docs/sandbox.md`, `docs/ghc-runtime.md`,
`docs/privsep-testing.md` and `docs/haskell-openbsd.md`, service scripts
and both copies of the pinned bindings.

## Procedure

1. Compare the full haskell-openbsd SHA and archive digest in both
   manifests. Follow startup through the server Main, CLI, Privsep
   and IPC patches. Map UID, paths, promises and inherited descriptors
   for each process and phase.
2. Reject `exec` and `error` promises. Avoid `proc`, `prot_exec`,
   `id` and `chown` without a documented phase-specific need. Validate
   paths before side effects, reveal exact configuration/credential files
   rather than whole directories, reject writable overlap with read-only
   paths, lock unveil, narrow pledge and abort on failure. Reject set-ID
   execution. A worker sharing a UID is not a separate Unix identity.
3. Check descriptor ownership on every receive chunk, close-on-exec
   errors, whole-frame deadlines, backpressure, signal blocking and
   worker death. Review threaded RTS boundaries and cancellation. Keep
   `SIMPLEX_PRIVSEP=1` opt-in with no direct fallback, parent `unix`/
   `recvfd` and worker `unix`/`sendfd`, fd-3 spawn normalization, filtered
   environment and orderly worker reaping. Distinguish clean
   frame-boundary EOF (normal exit) from truncated or malformed frames
   (nonzero failure). Review `scripts/test-packages.sh` for real negative
   and lifecycle probes and the native `openbsd` IPC tests.

## Acceptance and common failures

Update the privilege matrix, scripts, mirrored patches and documentation
together. Require native service and worker evidence on amd64 for both
backends, malformed-frame rejection, split upload/download, shutdown
reaping and RTS capability runs. Arm64 evidence must be non-emulated and
native; QEMU runs are diagnostic and remain pending release evidence.
Process flags alone cannot enumerate every permitted path. State which
isolation claims were reviewed, observed or remain unverified.
