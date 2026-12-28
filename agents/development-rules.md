# Development rules

## Start a task

1. Read the current request, check applicable authorization, branch and
   working tree. Work on `main` only and preserve unrelated edits.
2. Identify the owning skill in [SKILLS.md](../SKILLS.md), the related
   agent procedures in [README.md](README.md) and the human guides that
   define the contract. Do not guess commands or flags; trace them.
3. Use multiple parallel subagents for reconnaissance and independent
   work. Assign disjoint files and give every participant the same
   execution and security limits. See
   [subagent-coordination.md](subagent-coordination.md).
4. Scope the change: affected platforms, channels, storage variants,
   scripts, inputs, documentation and security obligations. State what
   the current request does and does not authorize. Never infer secret
   authorization from an earlier task.

## Investigate

- Prefer static inspection: read scripts, patches, manifests, workflows,
  manuals and guides. Trace options and paths to their source of truth.
- Never compile, boot VMs, enter guests, run native suites or execute
  destructive package tests locally. Reserve builds and native tests for
  authorized OpenBSD hosts or manual GitHub Actions runs.
- Read-only inspection tools and static checks are allowed when they do
  not build, mutate tracked files or touch production systems.
- Distinguish released behavior, current `main`, static review, native
  evidence and experiments. Never infer platform or feature support from
  a build target or a previous release.
- Do not run commands that trigger, cancel, approve or rerun workflows
  without explicit current authorization.

## Change

- Keep patches, scripts, manifests, manuals, guides and skills coherent.
  Update the source of reusable knowledge instead of duplicating it.
- Preserve unrelated edits and existing user changes. Do not revert or
  overwrite files you did not modify unless the task requires it.
- Keep proofs and checks honest: no disabled protections, no dropped
  coverage, no filtered diagnostics as release evidence, no guessed
  hashes, no rewritten history.
- Follow [coding-conventions.md](coding-conventions.md) and
  [security-invariants.md](security-invariants.md).

## Finish a task

1. Review affected human guides, examples, manuals and skills for every
   relevant change. Update inaccurate guidance; leave correct prose
   alone. Run the documentation procedure in
   [.agents/skills/simplex-docs/SKILL.md](../.agents/skills/simplex-docs/SKILL.md).
2. Run the applicable static checks from
   [static-analysis.md](static-analysis.md). Record exactly which commands
   ran, their results and any skipped or unavailable tools.
3. Have an independent reviewer check significant or high-risk changes.
   Integrate all findings, resolve conflicts and recheck the final diff.
4. Wait for every subagent to finish before ending the task. Finish the
   current task before taking the next queued prompt.
5. Report: files changed, checks actually run, unresolved blockers,
   pending native validation and the authorization actually used. Do not
   claim native behavior from static checks.

## Mutation authorization

- Commit, push, tag, dispatch, sign and publish require explicit current
  authorization for that action. A past authorization does not carry
  forward. Signing authorization is required even when `publish=false`
  and `diagnostic_toolchain` is empty because that configuration still
  requests signing.
- Never commit or push signing keys, credentials, private messages,
  connection strings or live database contents.
- When authorization is unclear or missing, stop and ask. A blocked
  result with a clear explanation is better than an unauthorized action.
