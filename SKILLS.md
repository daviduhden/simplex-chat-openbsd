# Repository skill index

[AGENTS.md](AGENTS.md) defines the operating limits for every procedure.
Use the full repository checkout for these skills. The source tarball
contains build inputs and this index. The development workflows and
skill directories live in the repository.

| Task | Procedure |
| --- | --- |
| Refresh SimpleX Chat, standalone MQ, vendored MQ and manifests | [Snapshots](.agents/skills/simplex-snapshot/SKILL.md) |
| Update GHC, Cabal, Hackage revisions and bootstrap inputs | [Toolchain](.agents/skills/simplex-toolchain/SKILL.md) |
| Regenerate and replay OpenBSD patches | [Patches](.agents/skills/simplex-patches/SKILL.md) |
| Audit pledge, unveil, haskell-openbsd, IPC and privsep | [Confinement](.agents/skills/simplex-confinement/SKILL.md) |
| Review storage variants, migrations and linkage | [Storage](.agents/skills/simplex-storage/SKILL.md) |
| Run static analysis, check coverage and diagnose Actions | [Validation](.agents/skills/simplex-validation/SKILL.md) |
| Package, sign, verify and publish a rolling snapshot | [Distribution](.agents/skills/simplex-distribution/SKILL.md) |
| Audit guides, mdoc, links, skills and bundle references | [Documentation](.agents/skills/simplex-docs/SKILL.md) |

Use these procedures together when a change crosses boundaries. Assign
parallel owners for unrelated work and a separate reviewer for high-risk
changes. Resolve conflicting edits and wait for every subagent before
finishing or starting the next task. A procedure grants no permissions.

## Documentation maintenance

For every relevant change, review the affected guides, examples,
manuals and skills. Check architecture, dependencies, pins, APIs,
commands, paths, flags, configuration, security, service accounts,
sandbox and IPC policy, databases, packaging, tests, workflows and
release behavior. Update reusable knowledge at its source. Verify the
index and links with `perl scripts/check-docs.pl`. Avoid cosmetic churn
when the documented contract is still correct.
