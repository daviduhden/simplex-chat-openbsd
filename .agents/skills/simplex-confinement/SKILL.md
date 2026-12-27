---
name: simplex-confinement
description: Review OpenBSD pledge, unveil, haskell-openbsd, service privileges and XFTP worker IPC.
---

# Confinement

Preserve fail-closed confinement. Start with `docs/privilege-separation.md`,
service scripts and both copies of the pinned bindings.

## Procedure

1. Compare the full haskell-openbsd SHA and archive digest in both
   manifests. Follow startup through the server Main, CLI, Privsep
   and IPC patches. Map UID, paths, promises and inherited descriptors
   for each process and phase.
2. Reject `exec` and `error` promises. Avoid `proc`, `prot_exec`,
   `id` and `chown` without a documented phase-specific need. Validate
   paths before side effects, lock unveil, narrow pledge and abort on
   failure. A worker sharing a UID is not a separate Unix identity.
3. Check descriptor ownership on partial frames, close-on-exec errors,
   backpressure and worker death. Review threaded RTS boundaries and
   cancellation. Keep `SIMPLEX_PRIVSEP=1` opt-in with no direct fallback.
   Review `scripts/test-packages.sh` for real negative and lifecycle probes.

## Acceptance and common failures

Update the privilege matrix and mirrored patches together. Require
native service and worker evidence on both architectures. Process flags
alone cannot enumerate every permitted path. State which isolation
claims were reviewed, observed or remain unverified.
