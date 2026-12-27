---
name: simplex-docs
description: Synchronize human guides, mdoc manuals, skill instructions and documentation checks.
---

# Docs

Keep user procedures accurate without exposing internal operating
instructions. Start with the changed interface and its source of truth.

## Procedure

1. Trace flags, paths, accounts, defaults, versions and workflow gates
   to the checked-in implementation and verified source revisions.
   Distinguish released behavior, static review, native evidence and
   experiments. Never infer support from a build target.
2. Review affected guides, manuals, examples and skills. Keep human
   navigation in `docs/README.md`, operating rules in `AGENTS.md`
   and reusable procedures in `SKILLS.md` and `.agents/skills/`.
   Leave accurate prose unchanged. Keep attribution and historical
   release evidence intact.
3. Check relative links, heading anchors, code fences, commands and
   options. Synchronize bundled docs and script names in
   `scripts/publish.pl`. Keep private instructions out of runtime docs.
   Review external references against primary sources when necessary.

## Acceptance and common failures

Run `perl scripts/check-docs.pl`, `mandoc -Tlint -W warning man/*.1`
and `git diff --check`. A valid link cannot prove an option still works.
Review rendered manuals and the user, administrator, developer and
agent paths independently. Report missing evidence and scope limits.
