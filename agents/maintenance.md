# Maintenance

## Documentation maintenance

For every relevant change, review the affected human guides, examples,
manuals and skills. A relevant change touches architecture, dependencies,
versions, pins, APIs, scripts, directories, build options, commands,
paths, flags, configuration, security, sandbox, privilege separation,
service accounts, databases, packaging, tests, workflows or release
procedures.

- Update reusable knowledge at its source. Put user and administrator
  contracts in `docs/`, mdoc contracts in `man/`, reusable agent steps in
  `.agents/skills/` and cross-task rules in `agents/`.
- Leave accurate prose alone. Avoid cosmetic churn when the documented
  contract is still correct. Do not rewrite historical release evidence
  or attribution.
- Keep current-state versions, paths, flags, script names and bundle
  references synchronized with the implementation and `scripts/publish.pl`.
- Distinguish released behavior, current `main`, static review, native
  evidence and experiments. Never imply support from a build target or a
  previous release.
- Keep human guides free of agent-only file names and instructions.
  Keep agent files concise, operational and wrapped near 72-80 columns.
- Run `perl scripts/check-docs.pl` after documentation, script, option,
  manifest or workflow changes. Run `mandoc -Tlint -W warning man/*.1`
  when manuals change and `git diff --check` before finishing.
- A valid link or syntax check cannot prove an option still works. Review
  external references and rendered manuals separately when interfaces
  change. See [../.agents/skills/simplex-docs/SKILL.md](../.agents/skills/simplex-docs/SKILL.md).

## Source and manifest maintenance

Refresh Chat, standalone MQ, vendored MQ and `haskell-openbsd` pins with
[../.agents/skills/simplex-snapshot/SKILL.md](../.agents/skills/simplex-snapshot/SKILL.md).
Review full commits, archive digests, Cabal constraints, gitlinks, API
compatibility, overrides and changelog evidence. Update source manifests,
`docs/development/upstream-updates.md` and [manifest docs](../docs/building/source-manifests.md)
when pairings or procedures change. Check `perl scripts/check-manifests.pl`.

## Toolchain maintenance

Maintain private GHC, cabal-install, bootstrap inputs, Hackage revisions
and offline caches with
[../.agents/skills/simplex-toolchain/SKILL.md](../.agents/skills/simplex-toolchain/SKILL.md).
Keep bootstrap and final tools distinct, update both channel and
architecture records, and synchronize [toolchain docs](../docs/building/toolchain.md)
and [bootstrap docs](../docs/building/bootstrap.md). Never compile locally.

## Patch maintenance

Regenerate and audit mirrored patches with
[../.agents/skills/simplex-patches/SKILL.md](../.agents/skills/simplex-patches/SKILL.md).
Keep shared Chat/vendored MQ patches identical, keep both
`haskell-openbsd` copies aligned and replay offline on both backends.
Update [patch docs](../docs/building/patches.md) when conventions or
patch inventories change. Never accept offsets, fuzz or rejects.

## Security and release maintenance

- Review confinement changes with
  [../.agents/skills/simplex-confinement/SKILL.md](../.agents/skills/simplex-confinement/SKILL.md)
  and update the privilege matrix, scripts, patches and security guides
  together.
- Review storage and linkage changes with
  [../.agents/skills/simplex-storage/SKILL.md](../.agents/skills/simplex-storage/SKILL.md).
- Review packaging, signing and release changes with
  [../.agents/skills/simplex-distribution/SKILL.md](../.agents/skills/simplex-distribution/SKILL.md),
  [release-policy.md](release-policy.md),
  [release process](../docs/development/release-process.md) and
  [packaging](../docs/building/packaging.md).
- Review workflow changes with [github-actions.md](github-actions.md) and
  [continuous integration](../docs/development/continuous-integration.md).
  Keep workflows manual with `workflow_dispatch` only.
- Keep `agents/README.md`, `SKILLS.md` and all skill front matter and
  sections aligned when adding or renaming procedures.
