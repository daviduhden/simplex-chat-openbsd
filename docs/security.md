# Security operations and repository hardening

This guide documents maintainer procedures and the GitHub security features
used by `daviduhden/simplex-chat-openbsd`. The public reporting policy is in
[.github/SECURITY.md](../.github/SECURITY.md).

## Source and build scope

The repository builds SimpleX Chat and SimpleXMQ from pinned upstream
snapshots plus OpenBSD patches and a private GHC/cabal-install toolchain.
Downloaded sources and bootstrap inputs are pinned by SHA-256 in `sources/*.tsv`
and verified before extraction. Patch replay requires zero fuzz and zero
offsets. Release validation checks checksums, archive members, modes,
symlinks, build metadata, commit pins, Cabal plans, license inventories, and
cross-variant manifests before publishing.

The supported version and scope are defined in `.github/SECURITY.md`. When a
fix changes a pin or patch, update the manifests, replay every affected
profile, rerun `sh scripts/check-static.sh`, and update the README or any
future changelog so advisory affected/fixed versions remain consistent.

## Private vulnerability reports and GitHub Security Advisories

1. Private vulnerability reporting is enabled for this repository. Reports
   arrive under **Security and quality -> Advisories** as a draft advisory in
   `Triage`. Do not copy report details into public issues, pull requests,
   discussions, or CI logs.
2. Review reproducibility and impact. Use confidential advisory comments for
   maintainer-only notes, or accept the report and open it as a draft advisory.
3. Prepare and test the fix privately using a temporary private fork when
   appropriate. Keep secrets out of commits and test logs; do not weaken or
   silence security checks to make a test pass.
4. Coordinate disclosure timing with the reporter. Credit accepted reporters
   in the advisory.
5. When warranted, request a CVE identifier through GitHub's advisory workflow.
   Do not request a CVE or publish an advisory without maintainer approval.
6. Publish the advisory after corrected source pins or release artifacts are
   ready. Link the corrected commit, version, or release and update the
   repository version records and release notes if applicable.

Published advisories are listed at
https://github.com/daviduhden/simplex-chat-openbsd/security/advisories.
This repository has no separate changelog file; if one is introduced, keep it
consistent with advisories, tags, and `sources/versions.tsv`.

## Dependency management

### Pinned sources and Haskell/Cabal inputs

GitHub's dependency graph and Dependabot do not natively parse the pinned
Haskell archives and numbered Cabal revisions in `sources/*.tsv`. Do not add
synthetic manifests to make the graph appear complete. Update upstream inputs
by reviewing upstream advisories and release notes, updating the affected
`sources/*.tsv` records and SHA-256 digests, refreshing patches where needed,
and replaying the source preparation for every affected profile and backend.

A committed freeze/index lock for Cabal resolution remains future work.
Artifact source bundles record the downloaded Hackage tarballs and
per-profile `SHA256SUMS` manifests, and `scripts/publish.pl` validates them
along with the digest-addressed download cache and a generated CycloneDX 1.4
SBOM. The `haskell-openbsd` binding package is pinned by full commit and
SHA-256 in both profiles, patched identically in both profiles, and shipped
with its BSD-3-Clause notice in the runtime license metadata. Offline builds
require operator-supplied prepopulated Cabal and source-archive caches via
`SIMPLEX_CABAL_CACHE` and `SIMPLEX_SOURCE_CACHE`; see
[reproducibility.md](reproducibility.md) and [release.md](release.md).

### Dependabot

The repository uses three distinct Dependabot features:

- **Dependabot alerts** are enabled remotely and scan supported manifests on
  the default branch.
- **Dependabot security updates** are enabled remotely and open pull requests
  for vulnerable dependencies when a supported manifest is present.
- **Dependabot version updates** are enabled locally by
  `.github/dependabot.yml`. The only supported ecosystem present is
  `github-actions`, covering `.github/workflows` and composite actions under
  `.github/actions`.

The configuration checks weekly, groups minor and patch action updates, leaves
major updates separate, and limits open pull requests to avoid volume. It does
not ignore any dependency or hide security updates. GitHub Actions are pinned
to full commit SHAs; Dependabot refreshes the same-line version comment along
with the SHA. Dependabot alerts for GitHub Actions are limited to semantic
version references, so SHA-pinned actions rely on version-update pull requests
and manual review of the GitHub Advisory Database.

When reviewing Dependabot pull requests, verify the upstream repository,
release notes, commit SHA, version comment, and workflow diff, then run the
static validation. Keep the SHA pinning policy; do not switch back to mutable
tags.

### Dependency graph, SBOM, and dependency review

The dependency graph for this repository recognizes GitHub Actions references
in workflows. It does not represent the Haskell/Cabal dependencies, so an
exported SPDX SBOM from the graph would be incomplete and must not be treated
as a full software bill of materials. Each native variant now includes a
generated CycloneDX 1.4 JSON inventory (`share/simplex/sbom.cdx.json`) derived
from the pinned manifests for its backend and the resolved Cabal plans;
`scripts/publish.pl` verifies its content and copies. This generated inventory
is provenance evidence, not a legal review or independent build attestation,
and Hackage resolution still needs a committed freeze/index lock for complete
reproducibility.

Dependency review applies to pull requests that change supported manifests and
the dependency-review action is designed to run on `pull_request` events.
Repository-authored workflows are restricted to `workflow_dispatch` only, and
Haskell/Cabal inputs have no native manifest support. No dependency-review
workflow is added under the current policy. Revisit this decision if a
supported manifest ecosystem is introduced or the workflow trigger policy
changes.

## Code scanning and static analysis

GitHub CodeQL default setup is managed in repository settings rather than in a
repository-authored workflow file. Do not add `.github/workflows/codeql.yml`
while default setup is active; choose one CodeQL configuration mechanism. As
of this audit, default setup is configured remotely for GitHub Actions
workflows. It is a GitHub-managed automatic workflow that runs on pushes and
pull requests targeting the default branch and on a weekly schedule, so it is
not covered by the `workflow_dispatch`-only rule for files in
`.github/workflows`. Because `AGENTS.md` requires manual-only repository
workflows, the maintainer must explicitly decide whether to keep default setup
as a GitHub-managed exception or disable it administratively; disabling it
removes automatic CodeQL Actions analysis unless the policy changes. Perl and
shell are not supported by CodeQL, and there is no buildable C/C++ target in
this repository; the C content is limited to small configuration headers and
patches.

`scripts/check-static.sh` is the local preflight for Perl syntax, shell syntax,
manifest consistency, script regression tests, workflow linting with
`actionlint`, YAML syntax validation when Ruby is available, shell analysis
with `shellcheck`, and whitespace checks. `STRICT_TOOLS=1` requires
`actionlint` and `shellcheck`. No custom SARIF
workflow is added because the repository has no maintained native SARIF
security analyzer for Perl or shell, actionlint diagnostics would duplicate
CodeQL's GitHub Actions coverage, and repository-authored workflows are kept
read-only except for the manual release job. Revisit SARIF integration if a
supported analyzer with maintained SARIF output is adopted.

## Secrets and secret scanning

No credentials, tokens, private keys, environment files, or certificate
private keys are committed. GitHub secret scanning and push protection are
enabled remotely. Secret scanning alerts are reviewed under **Security and
quality -> Secret scanning**; rotate exposed credentials first, then remove
them from the working tree and follow the provider's guidance. Do not rewrite
Git history or delete security alerts as part of routine cleanup. No secret
scanning alerts were reported at the December 2026 check.

`.gitignore` excludes local environment files, common private key/certificate
stores, and logs. If a future workflow requires credentials, store them in
GitHub Actions secrets or protected environment secrets, pass them through
environment variables rather than command lines, and never expose them to
untrusted pull-request code. Custom secret scanning patterns and generic
non-provider patterns are not available for this user-owned public repository
under the current plan; they require an eligible organization-owned repository
with GitHub Secret Protection. Validity checks apply only to some provider
patterns on eligible plans and are not supported for generic patterns. Do not
add fake placeholder secrets to test the scanner.

## GitHub Actions hardening

All repository-authored workflows are manually triggered with
`workflow_dispatch` only. Keep this property: do not add `push`,
`pull_request`, `pull_request_target`, `schedule`, `workflow_run`, or other
automatic triggers. The workflows must keep:

- explicit least-privilege permissions: repository default `contents: read`,
  and only the manual `publish` job in `native-release.yml` has
  `contents: write` plus `actions: read`;
- external actions pinned to full commit SHAs with a same-line `# vX.Y.Z`
  comment so Dependabot can update both the SHA and comment;
- `actions/checkout` with `persist-credentials: false`;
- job-level `timeout-minutes` and per-ref concurrency without cancelling a
  release build;
- untrusted inputs passed through environment variables, not interpolated into
  shell or Perl source;
- no secrets exposed to fork code or untrusted inputs, and no use of
  `pull_request_target` or `workflow_run`;
- runtime/source artifact allowlists, checksums, SBOMs, source download
  caches, version reports, and backend linkage invariants validated before
  publication; and
- signal-safe cleanup, atomic metadata writes, and private staging/lock
  handling in the build and packaging scripts.

`tests/run-tests.pl` enforces the manual-only trigger, SHA pinning, same-line
version comments, minimal top-level and publish-job permissions, disabled
checkout credential persistence, positive job timeouts, and non-cancelling
concurrency during static validation.

## Supply chain and release integrity

Release artifacts already carry SHA-256 manifests and are validated before
publication. Build provenance attestations are not currently generated because
changing release signing and OIDC permissions requires explicit maintainer
authorization. If approved, add `id-token: write` and `attestations: write` only
to the manual `publish` job, pin `actions/attest` to a full commit SHA, attest
the validated tarballs and checksum manifests, and document verification with
`gh attestation verify`. Do not add external accounts, paid services, or
unnecessary signing dependencies.

## Administrative security settings

The following settings are not stored in versioned files and require repository
administration. Read them with:

```sh
gh api repos/daviduhden/simplex-chat-openbsd \
  --jq '.security_and_analysis'
gh api repos/daviduhden/simplex-chat-openbsd/private-vulnerability-reporting
gh api repos/daviduhden/simplex-chat-openbsd/actions/permissions
gh api repos/daviduhden/simplex-chat-openbsd/actions/permissions/workflow
gh api repos/daviduhden/simplex-chat-openbsd/rulesets
```

Recommended administrative actions, in priority order:

1. Keep private vulnerability reporting, secret scanning, push protection,
   Dependabot alerts, and Dependabot security updates enabled. Review whether
   GitHub-managed CodeQL default setup is an intentional exception to the
   manual-only workflow policy; if kept, do not add an advanced CodeQL
   workflow alongside it. Require SHA pinning for GitHub Actions after
   verifying the existing pins:

   ```sh
   gh api --method PUT \
     repos/daviduhden/simplex-chat-openbsd/actions/permissions \
     --input - <<'JSON'
   {
     "enabled": true,
     "allowed_actions": "all",
     "sha_pinning_required": true
   }
   JSON
   ```

   `allowed_actions` remains `all` because the build uses the verified
   third-party `vmactions/openbsd-vm` action in addition to GitHub-maintained
   actions; all references are already pinned to full commit SHAs.

2. Add rulesets that block deletion and force-pushes or history rewrites of
   `main` (normal fast-forward pushes remain allowed) and block deletion or
   update of release tags, without requiring an external reviewer that would
   prevent a single maintainer from working. For example:

   ```sh
   gh api --method POST \
     repos/daviduhden/simplex-chat-openbsd/rulesets \
     --input - <<'JSON'
   {
     "name": "protect-main",
     "target": "branch",
     "enforcement": "active",
     "conditions": {
       "ref_name": {
         "include": ["~DEFAULT_BRANCH"],
         "exclude": []
       }
     },
     "rules": [
       {"type": "deletion"},
       {"type": "non_fast_forward"}
     ]
   }
   JSON

   gh api --method POST \
     repos/daviduhden/simplex-chat-openbsd/rulesets \
     --input - <<'JSON'
   {
     "name": "protect-release-tags",
     "target": "tag",
     "enforcement": "active",
     "conditions": {
       "ref_name": {
         "include": ["refs/tags/*"],
         "exclude": []
       }
     },
     "rules": [
       {"type": "deletion"},
       {
         "type": "update",
         "parameters": {"update_allows_fetch_and_merge": false}
       }
     ]
   }
   JSON
   ```

   If the maintainer needs to rewrite history or retag a release during an
   emergency, update the ruleset deliberately rather than weakening it
   permanently. Code scanning and dependency review are not added as required
   branch checks: CodeQL default setup is GitHub-managed rather than a
   repository-authored pull-request workflow, and dependency review has no
   supported manifest here and no pull-request workflow trigger policy.

3. Create a protected `release` environment for the manual publish job and
   restrict its deployment branches/tags to tags. Add `environment: release` to
   the `publish` job only after the environment exists and its protection rules
   are reviewed; avoid required reviewers that the sole maintainer cannot
   satisfy.

4. Do not attempt to enable generic secret scanning non-provider patterns or
   custom patterns here: they require an eligible organization-owned repository
   with GitHub Secret Protection. Validity checks are not supported for generic
   patterns and apply only to some provider patterns on eligible plans. Enable
   CodeQL C/C++ only if a real buildable C/C++ target is added.

Do not modify these remote settings or create security advisories, CVEs, or
releases without explicit maintainer authorization.
