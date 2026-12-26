# Security Policy

## Supported versions

Security fixes are developed against the current `main` branch and the source
pins recorded in `sources/versions.tsv`, `sources/chat.tsv`, `sources/mq.tsv`,
`sources/postgresql.tsv`, `sources/ghc.tsv`, `sources/cabal-install.tsv`,
`sources/bootstrap.tsv`, and `sources/toolchain.tsv`. The current versions are
`7.2.0.1` for SimpleX Chat and `7.2.0.2` for SimpleXMQ (see `sources/versions.tsv`).

Supported builds are the current `main` branch and tagged release builds
produced by this repository's manual release workflow whose commit and source
pins match `sources/*.tsv` and pass reproducible patch replay. Older snapshots,
modified patches, third-party packages, and binaries not produced by this
repository's build workflow are not supported.

## Scope

This policy covers the files maintained in this repository: the build and
release scripts, GitHub Actions workflows, source manifests, the patch series
under `patches/` (including `patches/ghc`, `patches/cabal-install`,
`patches/chat`, and `patches/mq`), and published binary and source archives.

The SimpleX Chat and SimpleXMQ upstream projects, GHC, cabal-install, Hackage
packages, OpenBSD packages, and vendored C libraries are maintained outside
this repository. Report vulnerabilities in those components to their
respective maintainers. Defects in this repository's patches, scripts,
manifests, workflows, or build and release process are in scope here even when
they affect an upstream component. If an upstream fix requires a new source
pin or patch in this repository, coordinate with us privately as well so the
pinned inputs and release artifacts can be updated.

## Reporting a vulnerability

Do not open a public GitHub issue, pull request, or discussion for a suspected
vulnerability, and do not post exploit details, credentials, private keys, or
other sensitive data in public channels or CI logs.

Use GitHub Private Vulnerability Reporting, which is enabled for this
repository:

https://github.com/daviduhden/simplex-chat-openbsd/security/advisories/new

The report is delivered privately to the repository maintainer and creates a
draft repository security advisory where the reporter and maintainer can
collaborate. No separate security email address is published for this
repository. If GitHub's private reporting form is unavailable, open a minimal
public issue asking the maintainer for an alternative private channel without
including any vulnerability details.

Include the information needed to reproduce and assess the issue:

- A summary of the vulnerability and its potential impact.
- The affected version from `sources/versions.tsv` and the tested Git commit.
- The target channel (`stable` or `current`), architecture, storage backend
  (`sqlite` or `postgresql`), and relevant OpenBSD and package versions.
- Step-by-step reproduction instructions and a minimal proof of concept with
  secrets, private addresses, and user data removed.
- Observed behavior, expected behavior, and any relevant logs with sensitive
  values redacted.
- Suggested fix or mitigation, if available.
- Whether the issue was found with AI assistance, if you wish to note it.

## Coordinated disclosure

The maintainer evaluates reports privately through GitHub Security Advisories,
may request clarification or an updated reproduction, and coordinates a fix
and regression checks before public disclosure. Response and remediation
depend on maintainer availability; no fixed response deadline, warranty, or
bug bounty is offered.

Please avoid public disclosure until a fix or mitigation is available and the
advisory has been published. The maintainer will coordinate disclosure timing
with the reporter, credit accepted reporters in the advisory, and publish
details after the corrected pins or artifacts are ready. Published advisories
are listed at:

https://github.com/daviduhden/simplex-chat-openbsd/security/advisories

Security advisories may request a CVE identifier through GitHub when
warranted. Affected and fixed versions in advisories must match the version
and source pins in `sources/versions.tsv`, `sources/*.tsv`, and `README.md`.
This repository does not maintain a separate changelog; if one is added,
advisory references and release notes must stay consistent with it.

## Dependencies and build inputs

- Upstream source archives are pinned by URL, full commit where applicable, and
  SHA-256 digest in `sources/*.tsv`. Do not replace pinned inputs with
  unpinned downloads.
- Patches are replayed with zero fuzz and zero offsets against fresh
  extractions. Review upstream changes and re-run `scripts/check-static.sh`,
  patch replay, and the relevant native validation before updating pins.
- GitHub Actions and reusable workflows are pinned to full commit IDs with the
  corresponding release tag in a same-line comment. Dependabot monitors
  GitHub Actions and the local composite action for version updates; Haskell,
  Cabal, Perl, and shell dependencies are reviewed manually because GitHub
  does not natively support them in this repository.
- Release artifacts include SHA-256 manifests. Verify them before extracting or
  installing binaries as described in `README.md`. Do not trust artifacts
  obtained outside the repository's release process.

Do not commit credentials, tokens, private keys, environment files, database
dumps, or other secrets. Use GitHub Actions secrets or environment secrets
only when a workflow genuinely needs them, and never expose them to workflows
triggered by untrusted code. See `docs/security.md` for maintainer procedures
and repository security settings.
