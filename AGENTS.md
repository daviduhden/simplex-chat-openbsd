# Working on simplex-chat-openbsd

Read [SKILLS.md](SKILLS.md), the relevant procedure and any local
instructions before editing. This repository builds independent OpenBSD
packages from frozen Chat and SimpleXMQ sources without Ports recipes.

## Start and finish a task

1. Check the current request, applicable authorization, branch and working
   tree. Preserve unrelated edits. Use multiple parallel subagents for
   reconnaissance and independent work. Assign disjoint files and tell
   every participant the same execution and security limits.
2. Trace the affected paths below. Prefer static inspection. Never compile,
   boot VMs or run native suites locally. Reserve builds and native tests
   for authorized OpenBSD hosts or manual GitHub Actions runs.
3. Review affected human guides, examples, manuals and skills with every
   relevant change. Update inaccurate guidance and reusable procedures.
   Leave correct documentation alone. Follow the [documentation procedure](.agents/skills/simplex-docs/SKILL.md).
4. Have an independent reviewer check significant changes. Integrate and
   verify all edits. Wait for every subagent to finish before ending the
   task. Finish the current task before taking the next queued prompt.
   Report actual checks, unresolved blockers and pending validation.

## Repository map

| Area | Start here |
| --- | --- |
| Frozen archives, Cabal inputs and overlays | `sources/`, `patches/`, `scripts/prepare-sources.pl` |
| Private compiler and application builds | `scripts/build-toolchain.sh`, `scripts/build.pl` |
| Installed services and confinement | `rc.d/`, `patches/mq/main/`, `patches/chat/simplexmq/`, [privilege separation](docs/privilege-separation.md) |
| Manual pages and human guides | `man/`, [guide index](docs/README.md), [privsep guides](docs/privsep.md) |
| Checks and native evidence | `tests/`, `scripts/check-static.sh`, `.github/ci/` |
| Packages and publication | `scripts/package-openbsd.sh`, `scripts/publish.pl`, `.github/workflows/` |

## Nonnegotiable boundaries

- Use US English, portable Perl and sh, OpenBSD ksh where indicated, and
  mdoc for manuals. Keep local Chat and MQ Cabal projects isolated.
  Preserve separate upstream pins, private toolchains and strict hashes.
- Never weaken pledge, unveil, privilege separation or integrity checks.
  Never add `exec` or `error` promises. Keep XFTP privsep experimental,
  opt-in and fail-closed with no direct fallback. Preserve exact
  configuration-file unveil rules, read-only/writable overlap rejection
  and worker reaping. Keep signing keys outside builds, guests, logs and
  commits.
- Keep workflows manual with `workflow_dispatch` only. Require all
  applicable suites. Validate amd64 first and allow an amd64 full matrix
  to publish when native arm64 infrastructure is unavailable. Never
  publish simulated, emulated, or unvalidated arm64 packages; arm64
  publication requires non-emulated native validation on an authorized
  host. Fix causes without dropping coverage. Static checks do not prove
  native behavior.
- Work on `main` only. No release branches, force pushes or rewritten
  history. Use the configured Git identity unchanged. Never add agent
  authorship, coauthorship or attribution. Make small US English commits
  only when authorized. Never infer permission to commit, push, dispatch,
  tag or publish from earlier tasks. Confirm signing authorization even
  with `publish=false` when `diagnostic_toolchain` is empty. Use immutable annotated UTC date
  tags on the validated `main` commit.
