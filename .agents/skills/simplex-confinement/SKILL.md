---
name: simplex-confinement
description: Review OpenBSD pledge, unveil, haskell-openbsd, service privileges and XFTP worker IPC.
---

# Confinement

Preserve fail-closed confinement. Start with the security overview,
privilege-separation architecture, IPC, sandbox, pledge, unveil,
privilege-matrix, GHC runtime and threat-model guides, service scripts
and both copies of the pinned bindings.

## Objective

Verify that processes keep least privilege across startup, serving,
shutdown and experimental XFTP worker IPC. Identify any added promise,
path, descriptor, network access, service account or process boundary
and confirm it is documented, minimal and fail-closed.

## When to use

Use for changes to `rc.d/`, server Main or CLI startup, privilege
separation and IPC code, pledge or unveil calls, service accounts,
`haskell-openbsd` pins or patches, worker lifecycle, descriptor passing,
and any security or sandbox documentation.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the security invariants.
- Read the [security overview](../../../docs/security/overview.md),
  [sandboxing](../../../docs/security/sandboxing.md),
  [pledge](../../../docs/security/pledge.md),
  [unveil](../../../docs/security/unveil.md),
  [privilege matrix](../../../docs/security/privilege-matrix.md),
  [threat model](../../../docs/security/threat-model.md) and
  [supply chain](../../../docs/security/supply-chain.md) guides.
- Read [privilege separation](../../../docs/architecture/privilege-separation.md),
  [IPC and descriptor passing](../../../docs/architecture/ipc.md) and
  [GHC runtime](../../../docs/architecture/ghc-runtime.md).
- Inspect both pinned `haskell-openbsd` copies and the native test
  inventory. Do not compile or boot guests locally.

## Relevant files

- `rc.d/`, `patches/mq/main/`, `patches/chat/simplexmq/`,
  `patches/chat/haskell-openbsd/`, `patches/mq/haskell-openbsd/`.
- `sources/chat.tsv`, `sources/mq.tsv`, `sources/versions.tsv`,
  `sources/chat.project`, `sources/mq.project`.
- `scripts/test-packages.sh`, `scripts/test-upstream.ksh`,
  `scripts/prepare-sources.pl`, `scripts/build.pl`, `scripts/publish.pl`.
- `tests/` and the native `openbsd` IPC tests.

## Procedure

1. Compare the full haskell-openbsd SHA and archive digest in both
   manifests. Follow startup through the server Main, CLI, Privsep and
   IPC patches. Map UID, paths, promises and inherited descriptors for
   each process and phase.
2. Reject `exec` and `error` promises. Avoid `proc`, `prot_exec`, `id`,
   `getpw`, `chown`, `dpath`, `fattr` and `flock` without a documented
   phase-specific need. Transient `prot_exec` is permitted only as the
   worker exec ceiling. Validate paths before side effects, reveal exact
   configuration and credential files rather than whole directories,
   reject writable overlap with read-only paths, lock unveil, narrow
   pledge and abort on failure. Reject set-ID execution. A worker sharing
   a UID is not a separate Unix identity.
3. Check descriptor ownership on every receive chunk, close-on-exec
   errors, whole-frame deadlines, backpressure, signal blocking and
   worker death. Review threaded RTS boundaries and cancellation. Keep
   `SIMPLEX_PRIVSEP=1` opt-in with no direct fallback, parent `unix` and
   `recvfd`, worker `unix` and `sendfd`, fd-3 spawn normalization,
   filtered environment and orderly worker reaping. Distinguish clean
   frame-boundary EOF (normal exit) from truncated or malformed frames
   (nonzero failure).
4. Review `scripts/test-packages.sh` for real negative and lifecycle
   probes and the native `openbsd` IPC tests. Update the privilege matrix,
   scripts, mirrored patches and documentation together.

## Restrictions

- Static inspection only on the development host. Never compile, boot
  VMs, enter guests or run native suites locally.
- Never weaken pledge, unveil, privilege separation or integrity checks,
  and never add `exec` or `error` promises to make a change pass.
- Do not commit, push, dispatch, sign, tag or publish without explicit
  current authorization. Keep secrets and keys out of logs and commits.
- Coordinate parallel work through disjoint file ownership and an
  independent security reviewer for significant changes.

## Checks

- Run the applicable commands in
  [agents/static-analysis.md](../../../agents/static-analysis.md),
  including `perl scripts/check-docs.pl` for changed guides, manuals or
  skills and `perl scripts/check-manifests.pl` for changed pins.
- Replay application patches offline with `scripts/prepare-sources.pl`
  after patch changes. State that static checks cannot prove sandbox or
  IPC enforcement.

## Acceptance criteria

Update the privilege matrix, scripts, mirrored patches and documentation
together. Require native service and worker evidence on amd64 for both
backends, malformed-frame rejection, split upload/download, shutdown
reaping and RTS capability runs. Arm64 evidence must be non-emulated and
native; QEMU runs are diagnostic and remain pending release evidence.
Process flags alone cannot enumerate every permitted path. State which
isolation claims were reviewed, observed or remain unverified.

## Common failures

- A path is revealed as a directory or writable and read-only roots
  overlap through symlinks or normalization.
- A new promise or helper silently widens privileges, uses set-ID
  execution or allows a fallback path when the worker fails.
- Frame truncation, oversized input, descriptor leaks, worker crash or
  SIGTERM shutdown is not handled or not probed.
- Documentation or only one copy of a mirrored patch is updated, leaving
  the privilege matrix or manifests inconsistent.

## Expected result

Return a concise confinement review: files changed, promise and path map
for each process and phase, which claims were statically reviewed,
observed natively or remain unverified, static checks run, and pending
native or arm64 validation. Stop and report blockers instead of
weakening a control or claiming enforcement without evidence.
