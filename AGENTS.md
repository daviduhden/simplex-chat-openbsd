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
