# Contributing

All contributions are welcome, including those created or assisted by artificial intelligence (AI).

**The use of AI is explicitly permitted**, without any requirement to disclose its use.

All changes must be appropriately tested and verified before submission, regardless of whether they were produced manually or with AI assistance.

Contributors are responsible for ensuring that their changes work as intended and do not introduce regressions.

## Plan the change

Read [AGENTS.md](AGENTS.md), [README.md](README.md), and the relevant guides under [docs/](docs/):

- [docs/architecture.md](docs/architecture.md) describes the pipeline,
  variants, trust boundaries, and platform matrix.
- [docs/audit.md](docs/audit.md) summarizes the design decisions and
  remaining native validation.
- [docs/toolchain.md](docs/toolchain.md), [docs/bootstrap.md](docs/bootstrap.md),
  and [docs/reproducibility.md](docs/reproducibility.md) describe the private
  GHC and cabal-install build, pinned inputs, offline cache, and replay.
- [docs/openbsd-patches.md](docs/openbsd-patches.md) describes how the GHC,
  cabal-install, and SimpleX patch series are maintained.
- [docs/services.md](docs/services.md) documents service setup, PostgreSQL
  storage, migrations, backups, resource limits, and the OpenBSD pledge/unveil
  policy.
- [docs/privilege-separation.md](docs/privilege-separation.md) documents the
  per-executable sandbox matrix, the pinned `haskell-openbsd` bindings, and
  the experimental XFTP file-worker separation.
- [docs/native-validation.md](docs/native-validation.md) is the disposable
  OpenBSD validation runbook for amd64 and operator-provided arm64 hosts.
- [docs/release.md](docs/release.md) is the version, refresh, workflow, and
  publication checklist; [docs/packaging.md](docs/packaging.md) documents
  artifact layout and experimental `pkg_create` packaging.
- [docs/security.md](docs/security.md) documents the security policy,
  advisory workflow, dependency handling, and GitHub security settings.

## Report a security vulnerability

Do not report security vulnerabilities in public issues, pull requests, or
discussions. Use GitHub Private Vulnerability Reporting at
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories/new
and follow [.github/SECURITY.md](.github/SECURITY.md). Keep credentials,
invitations, private keys, live databases, and raw sensitive diagnostics out
of commits, issues, pull requests, and CI logs.

Keep this build independent of the OpenBSD Ports tree and package recipes.
Preserve Chat's vendored SimpleXMQ pin independently of standalone SimpleXMQ,
and apply Cabal metadata revisions before replaying patches. Keep every
workflow manually triggered with `workflow_dispatch` only, pin actions to
immutable commits, and keep write permissions limited to the explicit manual
publication job.

Describe the existing behavior, the intended result, and any compatibility,
security, migration, or recovery implications. Keep unrelated changes
separate.

## Validate changes

Run the static validation and its unit tests before committing:

```sh
sh scripts/check-static.sh
perl scripts/check-manifests.pl
perl tests/run-tests.pl
```

When `shellcheck` and `actionlint` are available, also run:

```sh
STRICT_TOOLS=1 sh scripts/check-static.sh
```

On OpenBSD, also validate manuals with `mandoc -T lint -W warning man/*.1`.

The static checks cover shell and Perl syntax, manifest consistency, script
regressions, and workflow properties. Keep new scripts and workflows covered
by these checks.

For source manifest or patch changes, update the pinned digests and commit IDs
in `sources/*.tsv` and replay every affected profile against fresh trees. Do
not commit patch offsets or fuzz; replay must complete with zero fuzz and zero
offset for both SQLite and PostgreSQL profiles:

```sh
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat" /path/to/cache sqlite
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq" /path/to/cache sqlite
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl chat "$work/chat-pg" /path/to/cache postgresql
SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl mq "$work/mq-pg" /path/to/cache postgresql
```

The cache contains files named by their SHA-256 digest. A normal SimpleX
build with `SIMPLEX_OFFLINE=1` also requires `SIMPLEX_CABAL_CACHE` to point at a
prepopulated Cabal directory containing the index and package/store cache and
`SIMPLEX_SOURCE_CACHE` to point at the digest-addressed source archive cache.

For toolchain changes, replay the pinned toolchain sources and bootstrap plan
with `SOURCE_OFFLINE=1 perl scripts/prepare-toolchain.pl` as described in
[README.md](README.md). Use a fresh destination directory and a cache whose
entries are addressed by their SHA-256 digest.

Run native builds, toolchain smoke tests, guest workflows, and release checks
only when those stages are required and authorized. Report native builds,
smoke tests, and release publication only when those stages actually ran;
state clearly which checks were static-only and which native validation
remains pending. Do not add automatic workflow triggers. Keep test identities
disposable, relays private, and credentials, invitations, live databases, and
raw upstream diagnostics out of review material.

## Documentation and artifacts

Write documentation, comments, and user-facing output in US English. Update
the manuals and guides when changing commands, options, storage backends,
services, or sandbox paths, and keep the PostgreSQL and SQLite behavior
documented separately where they differ.

Preserve upstream notices and the root BSD-3-Clause `LICENSE` in artifacts,
and review the license obligations for vendored libraries and resolved Cabal
dependencies before redistributing artifacts. Update the artifact allowlists
and documentation when adding scripts, documentation, or runtime files. Do not
commit generated files, build outputs, caches, temporary logs, secrets,
private keys, credentials, database dumps, or other unrelated artifacts.
Review `git status` and the staged diff before committing.
