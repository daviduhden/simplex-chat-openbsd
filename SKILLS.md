# Repository skill index

[AGENTS.md](AGENTS.md) defines the operating limits for every procedure.
The agent procedure map is [agents/README.md](agents/README.md). Precedence
is `AGENTS.md` > `SKILLS.md` > the selected skill > linked human docs.
A procedure grants no permissions and never overrides repository policy.

Use the full repository checkout for these skills. The source tarball
contains build inputs, this index, `AGENTS.md`, and the `agents/`
procedures. The development workflows and `.agents/skills/` directories
live only in the repository.

| Task | Procedure | Human guides |
| --- | --- | --- |
| Refresh latest Chat, standalone MQ, vendored MQ, dependency pins and manifests | [Snapshots](.agents/skills/simplex-snapshot/SKILL.md) | [Upstream updates](docs/development/upstream-updates.md), [source manifests](docs/building/source-manifests.md) |
| Update a SimpleX Chat snapshot and review compatibility | [Snapshots](.agents/skills/simplex-snapshot/SKILL.md) | [Upstream updates](docs/development/upstream-updates.md), [source manifests](docs/building/source-manifests.md), [patches](docs/building/patches.md) |
| Update a SimpleXMQ snapshot and review compatibility | [Snapshots](.agents/skills/simplex-snapshot/SKILL.md) | [Upstream updates](docs/development/upstream-updates.md), [source manifests](docs/building/source-manifests.md), [patches](docs/building/patches.md) |
| Update GHC, Cabal, Hackage revisions and toolchain inputs | [Toolchain](.agents/skills/simplex-toolchain/SKILL.md) | [Toolchain](docs/building/toolchain.md), [bootstrap](docs/building/bootstrap.md) |
| Regenerate, audit and replay OpenBSD patches | [Patches](.agents/skills/simplex-patches/SKILL.md) | [Patches](docs/building/patches.md), [offline builds](docs/building/offline-builds.md) |
| Audit pledge, unveil, haskell-openbsd, IPC and privsep | [Confinement](.agents/skills/simplex-confinement/SKILL.md) | [Security](docs/security/overview.md), [privilege separation](docs/architecture/privilege-separation.md), [IPC](docs/architecture/ipc.md) |
| Review PostgreSQL, SQLite, SQLCipher and storage linkage | [Storage](.agents/skills/simplex-storage/SKILL.md) | [Services](docs/administration/services.md), [components](docs/architecture/components.md) |
| Run static analysis, check coverage and diagnose Actions | [Validation](.agents/skills/simplex-validation/SKILL.md) | [Testing](docs/development/testing.md), [continuous integration](docs/development/continuous-integration.md) |
| Package, sign, verify and publish a rolling snapshot | [Distribution](.agents/skills/simplex-distribution/SKILL.md) | [Release process](docs/development/release-process.md), [packaging](docs/building/packaging.md) |
| Audit guides, mdoc, links, skills and bundle references | [Documentation](.agents/skills/simplex-docs/SKILL.md) | [Contributing](docs/development/contributing.md), [guide index](docs/README.md) |

Use these procedures together when a change crosses boundaries. Assign
parallel owners for unrelated work and a separate reviewer for high-risk
changes. Resolve conflicting edits and wait for every subagent before
finishing or starting the next task. A procedure grants no permissions.

## Documentation maintenance

For every relevant change, review the affected guides, examples,
manuals and skills. Check architecture, dependencies, versions, pins,
APIs, scripts, directories, build options, commands, paths, flags,
configuration, security, sandbox, privsep, service accounts, databases,
packaging, tests, workflows and release procedures. Update reusable
knowledge at its source. Verify the index and links with
`perl scripts/check-docs.pl`. Avoid cosmetic churn when the documented
contract is still correct.
