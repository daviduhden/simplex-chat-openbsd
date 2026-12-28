# Architecture for agents

## Distribution model

The repository builds an independent OpenBSD distribution of the SimpleX
terminal client, SMP relay and XFTP file server. It does not use Ports
recipes. One native package installs all three programs, manuals and two
rc.d scripts for one OpenBSD channel, architecture and storage variant.
The two variants, SQLite/SQLCipher and PostgreSQL, install the same paths
and conflict. See [architecture overview](../docs/architecture/overview.md),
[components](../docs/architecture/components.md) and
[packaging](../docs/building/packaging.md).

## Source and patch model

`sources/` freezes full upstream commits, archive SHA-256 values, Cabal
metadata revisions, overlay inputs and package lists. Chat, standalone
MQ and vendored MQ maintain separate inputs; the pinned
`haskell-openbsd` library is reviewed in both Chat and MQ manifests.
Refreshing resolves latest upstream `master` snapshots and records any
override when Chat still names an older MQ tag. See
[source manifests](../docs/building/source-manifests.md) and
[upstream updates](../docs/development/upstream-updates.md).

`patches/` holds mirrored patches applied after pristine archives and
numbered Cabal revisions are extracted. Shared Chat/vendored MQ and MQ
changes stay identical. Replay must be clean with no offsets, fuzz,
rejects or reversals. See [patches](../docs/building/patches.md) and
[offline builds](../docs/building/offline-builds.md).

## Build model

Private GHC and cabal-install toolchains are bootstrapped per OpenBSD
channel and architecture, packaged with checksums and restored into a
private prefix. They are never global Haskell packages. Both application
profiles are built in isolated Cabal projects, with storage backend
selection kept separate from server storage modes. Native package
assembly, signing and lifecycle tests run only on authorized hosts or
manual workflows. Never compile or boot guests locally. See
[toolchain](../docs/building/toolchain.md),
[bootstrap](../docs/building/bootstrap.md),
[dependencies](../docs/building/dependencies.md) and
[reproducibility](../docs/building/reproducibility.md).

## Runtime and confinement model

Chat and administrative commands run with the calling account's
privileges. Server start paths use pledge and unveil with exact
configuration-file rules, read-only/writable overlap rejection and
set-ID execution rejection. SMP remains a single unprivileged process.
XFTP privilege separation is experimental, opt-in through
`SIMPLEX_PRIVSEP=1`, fail-closed with no direct fallback, and uses a
bounded local IPC protocol with descriptor passing and worker reaping.
See [security overview](../docs/security/overview.md),
[sandboxing](../docs/security/sandboxing.md),
[privilege separation](../docs/architecture/privilege-separation.md),
[IPC](../docs/architecture/ipc.md),
[GHC runtime](../docs/architecture/ghc-runtime.md) and
[OpenBSD integration](../docs/architecture/openbsd-integration.md).

## Evidence and release model

Manual workflows validate amd64 first across both channels and both
storage backends. Reports from isolated guests are aggregated and
checked by `.github/ci/report.py`; publication requires the full amd64
matrix. QEMU or emulated arm64 results are diagnostic only. Native arm64
publication requires non-emulated validation on an authorized host and
reviewed provenance support that is not yet implemented. See
[continuous integration](../docs/development/continuous-integration.md),
[testing](../docs/development/testing.md),
[release process](../docs/development/release-process.md) and
[release evidence](../docs/development/release-evidence.md).

## Documentation model

Human guides under `docs/` serve users, administrators and contributors.
`man/` holds mdoc manuals for the three commands. `AGENTS.md`,
`SKILLS.md`, `agents/` and `.agents/skills/` hold private operating
rules and reusable agent procedures. Keep contracts at their source and
never expose agent-only files in human guides. See
[contributing](../docs/development/contributing.md) and
[maintenance.md](maintenance.md).
