# AGENTS.md

- Keep this build independent of the OpenBSD Ports tree and package recipes.
- Refresh the source manifests and review archive hashes with each upstream
  change. Preserve Chat's vendored SimpleXMQ pin independently of standalone
  SimpleXMQ. Apply Cabal metadata revisions before replaying patches.
- Keep the two Cabal projects isolated. Audit the selected toolchain, library
  versions and linker dependencies separately on stable and current.
- Keep every workflow manually triggered with `workflow_dispatch` only; do
  not add `push`, `pull_request`, `schedule`, `workflow_run`, or other
  automatic triggers. Keep release publication manual and pin actions to
  immutable commits. The build job has read access. Only the release job
  needs write access.
- Use sh -n, shellcheck, actionlint, and clean zero-fuzz patch replay for
  static validation. Report native builds, smoke tests and release publication
  only when those stages actually ran.
- Write documentation, user-facing output, and comments in US English.
- Keep environment/build inputs isolated: resolve ghc and cabal only from
  TOOLCHAIN_PREFIX, clear host overrides, normalize archive timestamps with
  source-date-epoch or SOURCE_DATE_EPOCH, and require SIMPLEX_CABAL_CACHE for
  SIMPLEX_OFFLINE=1 builds.
- Preserve the strict artifact contract: update the runtime/source allowlists in
  scripts/publish.pl whenever build outputs, scripts, docs, or licenses change;
  keep the root BSD-3-Clause LICENSE in both source and runtime bundles.
- Keep PostgreSQL and SQLite variant boundaries explicit. PostgreSQL server
  sandbox code must remain guarded by dbServerPostgres, sandbox ports and Unix
  socket hosts must be validated, and release validation must check backend
  linkage for all three executables.
- Keep `haskell-openbsd` pinned to a full commit and SHA-256 with reviewed
  local patches, and keep both profiles' copies identical. Never add `exec` or
  `error` to confined server or worker promises. Keep the experimental
  `SIMPLEX_PRIVSEP=1` XFTP file worker separate from default service profiles
  until native OpenBSD validation is recorded.
- Keep generated provenance honest: SBOMs and plans are static inventories, not
  legal reviews or native validation. Never report static checks, replay, or a
  previous baseline workflow run as validation of new changes.

## Rolling distribution

- Work on main only. Never create release branches. Read SKILLS.md and
  distribute source, toolchain, compatibility, security, packaging, and
  release reviews among multiple subagents. Integrate their work and
  wait for every subagent to finish before starting another prompt.
- Resolve both official master refs with Git and gh once per refresh.
  Record full commits, dates, upstream Cabal versions, and SHA-256 hashes.
  Freeze all pins throughout build and publication.
- Compile only in manually dispatched GitHub Actions jobs or on authorized
  OpenBSD hosts. Local checks are limited to static validation, source
  verification, patch replay, and script tests without compilation.
- Require native installation, backend, service, sandbox, privilege
  separation, messaging, file transfer, restart, and removal tests for
  every published target. Keep unverified targets out of releases.
- Use annotated UTC YYYY-MM-DD tags with optional .N revisions on the
  exact validated main commit. Never move a tag. Rebuild if UTC rolls over.
  Verify draft downloads and checksums before making a release public.

## Mandatory release validation

- Keep all applicable upstream and local tests in manual CI. Inventory
  suites and exclusions in docs/test-inventory.md. Fix root causes.
  Never reduce coverage or relax confinement to pass a test.
- Validate both channels and backends on amd64 first. Require complete
  reports for this commit and run before starting any arm64 guest.
  Require the same four arm64 results before publishing any binaries.
  Identify emulation explicitly. Missing, skipped, pending, canceled,
  empty or inconsistent mandatory results block the next phase.
- Run native pledge, unveil, descriptor, IPC and privilege separation
  regression tests on both architectures. Reject exec and error promises.
  Keep private signing material out of all test and build guests.
