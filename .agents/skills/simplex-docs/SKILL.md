---
name: simplex-docs
description: Synchronize human guides, mdoc manuals, skill instructions and documentation checks.
---

# Docs

Keep user procedures accurate without exposing internal operating
instructions. Start with the changed interface and its source of truth.

## Objective

Synchronize human guides, examples, mdoc manuals, agent skills and
documentation checks with the implementation, while keeping released
behavior, current `main`, static review, native evidence and experiments
clearly distinguished.

## When to use

Use when architecture, dependencies, versions, pins, APIs, scripts,
directories, build options, commands, paths, flags, configuration,
security, sandbox, privilege separation, service accounts, databases,
packaging, tests, workflows or release procedures change, or when
auditing links, mdoc syntax, skill front matter or bundle references.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and [agents/README.md](../../../agents/README.md).
- Read the [guide index](../../../docs/README.md) and
  [contributing guide](../../../docs/development/contributing.md).
- Read the owning guide and the implementation for every changed flag,
  path, default, account, version or workflow gate.
- Confirm the task scope and whether any script, workflow or release
  mutation is authorized. Documentation work grants no such permission.

## Relevant files

- `docs/README.md` and the affected guides, examples, architecture,
  security, building, development, administration, getting-started and
  reference pages.
- `man/simplex-chat.1`, `man/smp-server.1`, `man/xftp-server.1`.
- `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `.github/SECURITY.md`.
- `AGENTS.md`, `SKILLS.md`, `agents/*.md`, `.agents/skills/*/SKILL.md`.
- `scripts/check-docs.pl`, `scripts/publish.pl` (documentation allowlist
  and bundle references), examples such as `*.ini.example` and
  `login.conf.example`.

## Procedure

1. Trace flags, paths, accounts, defaults, versions and workflow gates
   to the checked-in implementation and verified source revisions.
   Distinguish released behavior, static review, native evidence and
   experiments. Never infer support from a build target.
2. Review affected guides, manuals, examples and skills. Keep human
   navigation in `docs/README.md`, operating rules in `AGENTS.md` and
   reusable procedures in `SKILLS.md` and `.agents/skills/`. Leave
   accurate prose unchanged. Keep attribution and historical release
   evidence intact.
3. Check relative links, heading anchors, code fences, commands and
   options. Synchronize bundled docs and script names in
   `scripts/publish.pl`. Keep private instructions and agent-only file
   names out of runtime docs. Review external references against primary
   sources when necessary.
4. Review user, administrator, developer and agent paths independently.
   Verify the guide index lists every human page and `SKILLS.md` lists
   every skill. Keep skill front matter exact: `name` matches the skill
   directory and `description` is one line.

## Restrictions

- Static inspection only. Never compile, boot VMs or run native suites
  locally. Do not commit, push, dispatch, sign, tag or publish without
  explicit current authorization.
- Never expose `AGENTS.md`, `SKILLS.md`, `.agents/skills/` or `agents/`
  references in human guides, manuals, examples or installed content.
- Do not rewrite unrelated accurate documentation, remove historical
  evidence or add agent attribution, coauthorship or trailers.
- Use parallel subagents with disjoint file ownership for broad doc
  updates and an independent reviewer for policy or security changes.

## Checks

Run from the repository root and report actual results:

```sh
perl scripts/check-docs.pl
mandoc -Tlint -W warning man/*.1
git diff --check
```

Run `STRICT_TOOLS=1 sh scripts/check-static.sh` when scripts, workflows
or option lists changed and the tools are available.

## Acceptance criteria

`perl scripts/check-docs.pl` passes, every relative link and anchor
resolves, each Markdown file has one H1, tables are well formed, code
fences have languages, and changed manuals pass mandoc lint. Versions,
paths, option lists and bundle references match the implementation.
Human guides remain free of internal instructions. A valid link cannot
prove an option still works; report unverified behavior.

## Common failures

- Documentation describes released behavior, current `main`, an
  experiment or a build target interchangeably.
- A changed flag, path, service account, workflow input or version is
  updated in one guide but stale in README, manuals, examples or skills.
- A human guide links to or mentions agent instructions, or an installed
  guide references a checkout-only path.
- Links or anchors break, tables are malformed, code fences lack a
  language, or skill front matter drifts from its directory name.

## Expected result

Report the pages, manuals and skills reviewed, the source of truth used,
the exact documentation checks run, and any missing evidence or scope
limits. Leave accurate prose untouched and state which updated paths
remain pending verification on a native system when applicable.
