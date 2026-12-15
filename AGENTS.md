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
