# Working on simplex-chat-openbsd

Read [SKILLS.md](SKILLS.md), the relevant procedure and any local
instructions before editing. This repository builds independent OpenBSD
packages from frozen Chat and SimpleXMQ sources without Ports recipes.

## Purpose and architecture

The unit of distribution is one native OpenBSD package for one channel,
architecture and storage variant. Chat, `smp-server` and `xftp-server`
travel together. Releases are rolling snapshots of the latest reviewed
upstream `master` commits frozen by full commit and archive SHA-256,
identified by immutable annotated UTC date tags (`YYYY-MM-DD` and
`YYYY-MM-DD.N`) on `main`; upstream Cabal versions remain independent.
Frozen upstream archives, numbered Cabal revisions, overlays and mirrored
OpenBSD patches in `sources/` and `patches/` feed private GHC and
cabal-install toolchains built by `scripts/`. Services run with pledge,
unveil and privilege separation; XFTP privilege separation is
experimental and opt-in. See [architecture](docs/architecture/overview.md)
and [security](docs/security/overview.md).

## Repository map

| Area | Start here |
| --- | --- |
| Frozen archives, Cabal inputs and overlays | `sources/`, `patches/`, `scripts/prepare-sources.pl` |
| Private compiler and application builds | `scripts/build-toolchain.sh`, `scripts/build.pl` |
| Installed services and confinement | `rc.d/`, `patches/mq/main/`, `patches/chat/simplexmq/`, [privilege separation](docs/architecture/privilege-separation.md) |
| Manual pages and human guides | `man/`, [guide index](docs/README.md) |
| Checks and native evidence | `tests/`, `scripts/check-static.sh`, `scripts/preflight.sh`, `.github/ci/` |
| Packages and publication | `scripts/package-openbsd.sh`, `scripts/publish.pl`, `.github/workflows/` |

Directory and artifact details are in [agents/repository-map.md](agents/repository-map.md).

## Critical components

- `sources/*.tsv`, `sources/versions.tsv` and `sources/*.project` freeze
  commits, digests, versions, index states and Cabal profiles. Keep Chat
  and MQ projects isolated and shared pins byte-identical.
- `patches/` mirrors Chat, MQ, GHC and cabal-install changes. Replay must
  be clean from recorded hashes with no offsets, fuzz or rejects.
- `scripts/` implements snapshot refresh, toolchain and application
  builds, guest control, packaging, signing, publication and checks.
- `rc.d/` and the server patches define installed services, accounts and
  sandbox policies. `man/` holds the mdoc manuals.
- `.github/workflows/` holds manual-only validation and release gates;
  `.github/ci/report.py` records and validates native suite evidence.

## Task workflow

1. Check the current request, applicable authorization, branch and
   working tree. Preserve unrelated edits. Use multiple parallel
   subagents for reconnaissance and independent work. Assign disjoint
   files and tell every participant the same execution and security
   limits.
2. Trace the affected paths. Prefer static inspection. Never compile,
   boot VMs or run native suites locally. Reserve builds and native tests
   for authorized OpenBSD hosts or manual GitHub Actions runs.
3. Review affected human guides, examples, manuals and skills with every
   relevant change. Update inaccurate guidance and reusable procedures.
   Leave correct documentation alone. Follow the
   [documentation procedure](.agents/skills/simplex-docs/SKILL.md).
4. Have an independent reviewer check significant changes. Integrate and
   verify all edits. Wait for every subagent to finish before ending the
   task. Finish the current task before taking the next queued prompt.
   Report actual checks, unresolved blockers and pending validation.

Start and finish rules are detailed in
[agents/development-rules.md](agents/development-rules.md).

## Execution restrictions

- No local compilation, VM boot, guest execution or native test suites.
- Builds, native validation and release runs occur only on authorized
  OpenBSD hosts or manual GitHub Actions runs dispatched with current
  authorization.
- Keep static checks separate from native evidence. Static analysis
  never proves runtime, sandbox or package behavior.
- Do not start the next queued prompt while the previous task is
  incomplete or a subagent is still running.

## Code and documentation conventions

- Use US English, portable Perl and sh, OpenBSD ksh where indicated, and
  mdoc for manuals. Keep local Chat and MQ Cabal projects isolated.
  Preserve separate upstream pins, private toolchains and strict hashes.
  Keep the toolchain work directory private across stages. Verify its
  owner, mode and parent chain before reusing prepared sources.
  Keep guest export destinations tied to the trusted version inventory.
  Relinquish root and supplementary groups before reading builder output.
- Keep changes minimal and consistent with surrounding code. Do not add
  cosmetic churn or unrelated cleanup.
- Human guides live in `docs/`; agent procedures live in `agents/`,
  [SKILLS.md](SKILLS.md) and `.agents/skills/`. Never expose internal
  operating instructions or agent file names in human guides.
- Update reusable knowledge at its source. Run `perl scripts/check-docs.pl`
  after documentation, script or option changes.

See [agents/coding-conventions.md](agents/coding-conventions.md) and
[agents/maintenance.md](agents/maintenance.md).

## Git policy

- Work on `main` only. No release branches, force pushes or rewritten
  history.
- Use the configured Git identity unchanged. Never add agent authorship,
  coauthorship or attribution.
- Make small, coherent US English commits only when authorized. Never
  infer permission to commit, push, dispatch, tag or publish from earlier
  tasks.
- Confirm signing authorization even with `publish=false` when
  `diagnostic_toolchain` is empty.
- Use immutable annotated UTC date tags on the validated `main` commit.
  Never retarget, reuse, delete or overwrite a tag or draft release.

See [agents/release-policy.md](agents/release-policy.md) and
[agents/github-actions.md](agents/github-actions.md).

## Testing and validation policy

- Follow [agents/testing-policy.md](agents/testing-policy.md) and
  [agents/static-analysis.md](agents/static-analysis.md).
- Keep workflows manual with `workflow_dispatch` only. Require all
  applicable suites. Validate amd64 first and allow an amd64 full matrix
  to publish when native arm64 infrastructure is unavailable.
- Never publish simulated, emulated, or unvalidated arm64 packages. Any
  arm64 publication requires non-emulated native validation on an
  authorized host. The current workflow does not implement that path.
- QEMU or emulated arm64 runs are diagnostic only. Never use filtered
  diagnostics or reused compilers as release evidence.
- Fix causes without dropping coverage or accepting unexpected skips,
  pending cases or missing reports. Add regression checks for failures.

## Security policy

- Never weaken pledge, unveil, privilege separation or integrity checks.
- Never add `exec` or `error` promises. Avoid `proc`, `prot_exec`, `id`,
  `chown`, `getpw`, `dpath`, `fattr` and `flock` without a documented,
  reviewed phase-specific need; transient `prot_exec` is only for the
  worker exec ceiling.
- Preserve exact configuration-file unveil rules, read-only/writable
  overlap rejection, set-ID execution rejection, store checks, fail-closed
  behavior with no direct fallback, and worker reaping.
- Keep XFTP privilege separation experimental, opt-in through
  `SIMPLEX_PRIVSEP=1` and disabled by default.
- Keep signing keys outside builds, guests, logs and commits. Never print,
  expose or commit key material or live credentials.
- Do not disable protections to make a build, test or service pass.

See [agents/security-invariants.md](agents/security-invariants.md).

## Subagent coordination

Use parallel subagents for reconnaissance and independent work. Give
each owner disjoint files and the same execution and security limits.
Use a separate reviewer for significant or high-risk changes. Integrate
all edits, resolve conflicts, and wait for every subagent to finish
before ending the task or starting the next queued prompt. Never run
concurrent incompatible edits. See
[agents/subagent-coordination.md](agents/subagent-coordination.md).

## References

- [SKILLS.md](SKILLS.md): task-to-skill routing and documentation policy.
- [agents/README.md](agents/README.md): precedence and agent procedure map.
- [docs/README.md](docs/README.md): human guide index.
- [CONTRIBUTING.md](CONTRIBUTING.md): contribution and review criteria.
- [.github/SECURITY.md](.github/SECURITY.md): private vulnerability reporting.
