# Subagent coordination

## When to delegate

Use multiple parallel subagents for reconnaissance across broad areas and
for independent work that can proceed on disjoint files. Examples:
mapping affected scripts and docs while another owner reviews manifests,
or preparing separate documentation or validation slices. Keep simple
single-file edits in the main task when delegation adds no value.

## Assign disjoint ownership

- Give every subagent an explicit list of files or directories it may
  edit and a clear task outcome. No two writers share a file.
- Read-only reconnaissance agents may overlap. Writing agents must not
  run concurrent incompatible edits to the same file, generated artifact
  or branch state.
- Tell every participant the same execution and security limits as the
  main task. Include: no local compile or VM, no native tests, no commit,
  push, tag, dispatch, signing, publish or workflow trigger without
  explicit current authorization, no key exposure and no unrelated edits.
- Provide the relevant context directly in the prompt; subagents start
  with fresh context.

## Independent review

Have an independent reviewer check significant changes, especially
policy, security, privilege separation, IPC, signing, release gates,
workflow changes, manifests, patches and broad documentation rewrites.
The reviewer should inspect the integrated diff and trace contracts to
source. Do not ask the authoring agent to be the sole reviewer of its own
high-risk change.

## Integration and completion

1. While subagents work, continue only on non-overlapping tasks. Do not
   edit files owned by a running writer.
2. When results arrive, inspect and integrate edits, resolve conflicts
   and verify links, paths and policy markers.
3. Wait for every subagent to finish before ending the task. Never end
   the task while a child is running.
4. Run the applicable static checks after integration and report actual
   results and unresolved blockers.
5. Finish the current task before taking the next queued prompt. Never
   start the next queued prompt while the previous task is incomplete.

## Reporting from subagents

Ask each subagent to return a concise list of files written or changed,
checks actually run, evidence found and any blockers or open questions.
Do not let subagents claim native validation or authorization they do not
have. A subagent procedure grants no permission to mutate Git or release
state.
