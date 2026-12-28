# Agent procedures

This directory holds internal operating guidance for coding agents. It is
not human-facing documentation and must not be installed or referenced
from files under `docs/`. Human guides live in [docs/README.md](../docs/README.md).

## Precedence

Apply rules in this order:

1. [AGENTS.md](../AGENTS.md): repository policy, limits and authorization.
2. [SKILLS.md](../SKILLS.md): task routing and documentation maintenance.
3. The selected skill in `.agents/skills/<name>/SKILL.md`: detailed steps.
4. Linked human guides under `docs/`: product and procedure reference.

A lower level never weakens a higher one. A procedure or guide grants no
permission to compile, commit, push, dispatch, sign, tag or publish.
Current user authorization is required for every mutation.

## Procedure index

| File | Use for |
| --- | --- |
| [architecture.md](architecture.md) | Architecture, source, build and documentation model |
| [repository-map.md](repository-map.md) | Directories, key files, caches and entry scripts |
| [coding-conventions.md](coding-conventions.md) | Code, patch, manual and Git conventions |
| [development-rules.md](development-rules.md) | Start and finish workflow and reporting |
| [static-analysis.md](static-analysis.md) | Scope-to-check matrix and exact commands |
| [testing-policy.md](testing-policy.md) | Native evidence, CI suites and coverage rules |
| [github-actions.md](github-actions.md) | Manual workflows, dispatch and signing safety |
| [release-policy.md](release-policy.md) | Rolling versions, tags, gates and rebuilds |
| [security-invariants.md](security-invariants.md) | Pledge, unveil, privsep and key invariants |
| [subagent-coordination.md](subagent-coordination.md) | Parallel ownership and independent review |
| [maintenance.md](maintenance.md) | Documentation and source/toolchain maintenance |

## Audience boundary

- Human guides, examples, manuals, installed files and release assets
  must stand alone. Never put `AGENTS.md`, `SKILLS.md`, `.agents/skills/`
  or `agents/` references in `docs/`, `man/`, `README.md` or shipped
  configuration examples.
- Keep internal authorization details, agent workflow and private
  operating instructions out of runtime documentation and packages.
- Agent procedures may link to human guides. Human guides may not link
  back into agent-only material.
- Do not duplicate human contracts here. Point to the owning guide and
  state only the operational rules an agent needs to avoid mistakes.

## Adding or updating procedures

1. Identify the owning skill and the human guide that defines the
   contract. Read both, plus `AGENTS.md` and `SKILLS.md`.
2. Update reusable knowledge at its source. Put task steps in the skill,
   cross-task rules in `agents/`, and user/administrator instructions in
   `docs/`. Avoid copying changing commands into several places.
3. Keep lines near 72-80 characters, use US English and relative links.
   Use one H1 per file and a language on every code fence.
4. Preserve the exact front matter format for `.agents/skills/`: `name`
   matches the directory and `description` stays on one line.
5. Verify every relative link and referenced path exists. Run
   `perl scripts/check-docs.pl` and `git diff --check`.
6. Have an independent reviewer check changes to policy, security,
   release or skill files. A valid link does not prove a command works.

## Related files

- [AGENTS.md](../AGENTS.md)
- [SKILLS.md](../SKILLS.md)
- [CONTRIBUTING.md](../CONTRIBUTING.md)
- [docs/README.md](../docs/README.md)
