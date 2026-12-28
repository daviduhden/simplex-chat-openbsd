# Security invariants

Never weaken pledge, unveil, privilege separation or integrity checks to
make a build, test or service pass. Fix the cause. Review affected human
guides in [security overview](../docs/security/overview.md),
[sandboxing](../docs/security/sandboxing.md),
[pledge](../docs/security/pledge.md),
[unveil](../docs/security/unveil.md),
[privilege matrix](../docs/security/privilege-matrix.md),
[supply chain](../docs/security/supply-chain.md) and
[threat model](../docs/security/threat-model.md).

## Promise and path rules

- Never add `exec` or `error` promises. Do not add promises that are not
  required for the documented phase.
- Avoid `proc`, `id`, `getpw`, `chown`, `dpath`, `fattr` and `flock`
  without a documented, reviewed phase-specific need. Transient
  `prot_exec` is permitted only as the worker exec ceiling and must not
  widen the parent or long-lived processes.
- Validate paths before side effects. Use exact configuration and
  credential file unveils rather than whole directories. Reveal only the
  files each process and phase needs, lock unveil before serving and
  narrow pledge after startup.
- Reject writable paths that overlap read-only paths, including via
  symlinks or normalized paths. Reject set-ID or set-GID execution.
  Abort on sandbox setup failure rather than continuing unsandboxed.
- Process flags and pledge strings cannot enumerate every permitted path.
  State which isolation claims were reviewed, observed or remain
  unverified.

## Privilege separation and IPC

- Keep SMP and Chat as single unprivileged processes unless a reviewed
  design changes that boundary. A worker sharing a UID is not a separate
  Unix identity; do not claim otherwise.
- Keep XFTP privilege separation experimental, disabled by default,
  opt-in through `SIMPLEX_PRIVSEP=1` and fail-closed with no direct
  fallback. Never fall back to in-process file access when the split
  fails.
- Preserve store checks and worker reaping. Review descriptor ownership on
  every receive chunk, close-on-exec error handling, whole-frame
  deadlines, backpressure, signal blocking, worker death and orderly
  shutdown reaping.
- Keep parent promises to `unix`/`recvfd` and worker promises to
  `unix`/`sendfd` for the bounded IPC channel, fd-3 spawn normalization,
  filtered environment and clean frame-boundary EOF versus truncated or
  malformed frame failure.
- Review threaded RTS boundaries and cancellation with the GHC runtime
  constraints. Follow [architecture/ghc-runtime.md](../docs/architecture/ghc-runtime.md)
  and [architecture/ipc.md](../docs/architecture/ipc.md).

## Integrity and supply chain

- Preserve full commit pins, archive SHA-256 digests, numbered Cabal
  revisions, dated index states, strict package allowlists and private
  toolchains. Never edit a digest or weaken a hash check to match a
  different archive.
- Preserve package signature verification, pinned public key fingerprint,
  release asset allowlists, plan and SBOM correspondence and source/runtime
  bundle correspondence. Never bypass `scripts/publish.pl` checks.
- Keep signing keys and secret material outside builds, guests, logs,
  workflow artifacts, documentation and commits. Never print or expose
  `SIGNIFY_PACKAGE_KEY` or other credentials. Use disposable isolated data
  for migration and lifecycle tests; never point tests at production.
- Do not add automatic workflow triggers or write permissions outside the
  publication job. Keep actions pinned to immutable commits.

## Change review

- Any added file, path, descriptor, network access, promise, service
  account or privilege must be explained in the change and reflected in
  the privilege matrix, relevant guides, scripts and mirrored patches.
- Update scripts, patches and documentation together. Require independent
  security review for sandbox, IPC, signing or release-gate changes.
- Native service, worker IPC and negative probes are required before
  claiming enforcement on amd64. Arm64 evidence must be non-emulated and
  native; QEMU results are diagnostic only.
