# Supply chain and release security

This guide covers source review, build and signing boundaries, network
exposure, repository controls and incident response. See the
[security overview](overview.md), [threat model](threat-model.md),
[release process](../development/release-process.md),
[continuous integration](../development/continuous-integration.md) and
[release evidence](../development/release-evidence.md).

## Source review and pins

`scripts/snapshot.pl --refresh` updates the package date and both source
manifests once. It resolves both official `master` branches, downloads
by full commit, computes SHA-256, reads both Cabal files and reports the
MQ tag declared by Chat. It pairs the latest MQ master snapshot with
both the standalone and vendored MQ records even when Chat upstream
still names an older tag. Review API compatibility, check every
submodule against the frozen SHA, and record the pairing override in the
[upstream update guide](../development/upstream-updates.md). Review Cabal
constraints, index states, dependencies and security changes.

| Input | Pin and authority | Notes |
| --- | --- | --- |
| SimpleX Chat 7.2.0.1 | Commit `e016808e7f5cab2f2856979b4e67a62f17122d26`, archive SHA-256 `d045675d44fc2e413e27acd0cae1db7239e16d6d79b070e3c699ec0f1f151127` in `sources/chat.tsv` | Current frozen snapshot (package `20261231`, source epoch `1798734832`); upstream Cabal version is reported by `simplex-chat --version`. |
| SimpleXMQ 7.2.2.0 | Commit `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`, archive SHA-256 `f979a7241b3aec1737827c2994e25a597228aa96b1c2d43b70ef81563f750c2c` in `sources/mq.tsv` and as the vendored `main` in `sources/chat.tsv` | Deliberately paired with Chat; Chat's upstream `cabal.project` names `26ca36fe8a8c80bcaccad5c917f17d112c5e683b`, which differs only by a CI workflow PostgreSQL fsync change. |
| `direct-sqlcipher` | Commit `4cd53db5ffebb43e2431afddd567bb73bf1b4135`, archive SHA-256 `ce218b9152b15fbaccae04fac2478debf2a0cb3b2dd3416ceb0c5b6443075fe6` in both profiles | OpenBSD `+systemlib` patch links system SQLCipher; the added `cbits/direct-sqlcipher.c` is not compiled in that mode. |
| `base64-bytestring` | Commit `7d4eb383db1ff7876331e8cc568eee199717429f`, archive SHA-256 `5c36b136db2673a452a045bb8333c66cc5bc653a3db0333483ed1232bbaec205` in both profiles and all package lists | SimpleX fork provides `encodeInto`; no local patch group. |
| `haskell-openbsd` 3.0.0 | Commit `d081b2444b95a6536bc894b39dd61083e94bf340`, archive SHA-256 `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb` in both profiles | Reviewed separately; `+openbsd80` enabled. |
| Private toolchain | GHC 9.14.2 and cabal-install 3.16.1.0 from pinned inputs in `sources/ghc.tsv` and `sources/cabal-install.tsv` | Built per channel and architecture; bootstrap GHC 9.10.3 from OpenBSD packages. |

The current snapshot adds `SizedBuilder` encoding, statement caching
and an internal `ntruprime` library in SimpleXMQ, metadata-preserving
migration backups and updated Chat query plans, without adding a SQL
migration, wire protocol version or runtime INI option.

`scripts/prepare-sources.pl` verifies archive digests, creates fresh
trees, applies numbered Cabal revisions and replays patch series with
zero offset and fuzz. `scripts/check-manifests.pl` checks shared pins,
no global `allow-newer`, no remote project directives, `+openbsd80`,
dated `index-state` and the `openbsd ==3.0.*` constraints.
`scripts/check-static.sh` runs the documentation, manifest, patch and
script checks. Fresh replay in `scripts/preflight.sh` verifies both
profiles and backends on the Linux coordinator before a guest boots.
Review each upstream change against the local patches, native
interfaces, fixtures and migration history. Review Haskell dependency
revisions and npm fixtures separately from action updates.

The release pipeline uses `workflow_dispatch` only:

1. Preflight runs static checks, source hashes, exact patch replay,
   suite inspection and publication rules on `main`.
2. Each selected channel builds a private toolchain in a disposable
   OpenBSD guest.
3. Build jobs compile Chat and MQ in isolated projects as `simplexbuild`
   and record build metadata, resolved plans, linkage and the CycloneDX
   inventory.
4. The `sign` job validates the unsigned candidate, embeds and verifies
   the signify signature, then a fresh guest tests the signed package.
5. Separate guests run the `openbsd`, Chat and MQ suites.
6. `validate-amd64` requires 16 complete reports for both channels and
   both backends. Optional arm64 jobs run QEMU emulation after this gate
   and produce diagnostic reports only.
7. The `publish` job checks reports, packages, digests, date and tag,
   creates the annotated tag, verifies a draft download and publishes.

External GitHub Actions are pinned to full commit SHAs with a same-line
release comment, and checkouts set `persist-credentials: false`. The
Dependabot configuration covers GitHub Actions in workflows and the
local composite action directory; check the publisher and exact commit
of every external action, including suggested updates. Dependabot does
not manage Cabal or npm inputs.

## Permissions and sensitive data

| Context | Required boundary |
| --- | --- |
| Manual dispatch | Work from reviewed `main`. Keep repository workflows on `workflow_dispatch` only. External actions use immutable commits. Checkout credentials must not persist. Concurrency is serialized per ref without cancelling a run. |
| Diagnostic builds | The `build`, `build-arm64` and `upstream` jobs request `contents: read` and `actions: read` so a diagnostic run can inspect a prior completed run and download its toolchain artifact. They have no write access. A diagnostic toolchain skips signing, runs package and upstream suites for diagnosis only, and cannot publish or provide release evidence. |
| Guest provisioning | Root upgrades the disposable OS and installs official prerequisites. Builds and packaging run under the `simplexbuild` account. Only dedicated kernel probes use the root test harness; package lifecycle administration also needs root. |
| Online builds and fixtures | Guests boot fresh with cache disabled and reach official OpenBSD repositories during provisioning. Application builds run `cabal update` over HTTPS through `curl` unless an offline cache is prepared. Keep production data, credentials and secrets out of guests. Upstream Hspec database helpers can create and drop roles and databases and use trust authentication on isolated loopback; package tests use a separate socket-only cluster with peer authentication. |
| Signing | The `sign` job, and `sign-arm64` when `architectures=both` is selected with a fresh toolchain, use the `package-signing` environment and read-only repository access. Restrict that environment to reviewed `main` runs. Supply `SIGNIFY_PACKAGE_KEY` only to the signing step. Hosted arm64 runs use QEMU and cannot publish. |
| Publication | Only `publish` requests `contents: write`. It also needs `actions: read` to inspect the run and download artifacts. The job consumes signed packages and validation summaries without the signing key. Publication is amd64-only, requires the full matrix, a fresh toolchain and `package-signing` for the signed candidates, and preflight rejects `publish=true` with `architectures=both`. |

**A dispatch with `publish=false` can still sign packages.** The signing
step runs on a separate Ubuntu runner after candidate checks and before
fresh-guest lifecycle tests. With `publish=false` and
`architectures=both`, `sign-arm64` can still sign arm64 candidates; they
are unreleased and nonpublishable. Review changes to signing scripts,
checkout inputs, artifact parsers and workflow actions before dispatch.
Treat signed candidates from unfinished or failed runs as unreleased.

`scripts/sign-package.sh` disables shell tracing, sets `umask 077`,
stages the secret in a private temporary directory under
`RUNNER_TEMP` and removes it on normal exit or handled signals. It
embeds a signify signature in the native package, verifies it against
the pinned public key and updates the package digest. A forced runner
termination can bypass cleanup. Never reuse this runner as a build host
or store its temporary directory in an artifact.

Only the native package carries this signature. Obtain the checksum
manifests, validation summaries and other release assets through a
trusted channel. The aggregate `SHA256` and `SHA512` manifests cover
every release asset except themselves, including each native package. A
signature failure, unexplained key change, missing report or package
digest mismatch blocks promotion. The [release evidence](../development/release-evidence.md)
describes how to trace a candidate through the checks.

## Network exposure during provisioning and online builds

- Provisioning guests run `syspatch` (stable) or `sysupgrade -s`
  (current) and `pkg_add` from official OpenBSD repositories. Boot media
  and VM actions are trusted inputs.
- Online application builds run `cabal update` using HTTPS through
  `curl`; the native `openbsd` test project also updates its package
  index. To avoid network dependency, pre-populate digest-addressed
  source and Hackage caches and use the documented offline paths. The
  release workflow itself builds fresh online guests.
- Test jobs use a routing domain with local loopback for upstream
  suites. Test fixtures and package lifecycle tests are destructive;
  never reuse production credentials or a shared database. Treat the
  guest as network-capable during provisioning and fixture preparation.
- The publication job downloads workflow artifacts and verifies a draft
  through the GitHub API. It is the only job with repository write
  permission.

## Key handling and signing boundaries

Keep signing keys outside builds, guests, logs and commits. Never print,
expose or commit key material, database dumps, diagnostic logs or
environment files. Restrict the `package-signing` environment to
reviewed `main` runs and store the unencrypted signify secret key as
`SIGNIFY_PACKAGE_KEY`. Keep an offline backup. Changing the key also
requires updating the pinned public key, its fingerprint and the
installation instructions.

The public key is `docs/simplex-openbsd-pkg.pub`; its fingerprint is
checked against the copy embedded in `scripts/publish.pl` and the
installation documentation. Signing keys stay out of builds and guests,
and only the signing step receives the secret. Intermediate
`candidate-*` artifacts must never be distributed.

## Repository controls

Keep administrative settings separate from versioned workflow policy.
Use these read-only queries with appropriate repository access when
reviewing private reporting, repository protection and token defaults.

```sh
repo=repos/daviduhden/simplex-chat-openbsd
gh api "$repo" --jq '.security_and_analysis'
gh api "$repo/private-vulnerability-reporting"
gh api "$repo/actions/permissions"
gh api "$repo/actions/permissions/workflow"
gh api "$repo/rulesets"
gh api "$repo/environments/package-signing"
```

Verify branch and tag protection, allowed deployments to
`package-signing`, minimal token permissions, dependency alerts, secret
scanning and push protection. Check separately for provider-managed
scanning such as CodeQL. A denied or incomplete API response leaves the
setting unverified.

## Incident response

1. **Contain.** Pause signing and publication if an input, credential or
   release may be compromised. Restrict access to affected environments.
   Revoke exposed tokens and rotate credentials. If the package signing
   key may have leaked, stop trusting it and alert operators through an
   independently authenticated channel.
2. **Preserve evidence.** Record the release URL, tag object and target,
   full workflow SHA and run ID, filenames, hashes and affected targets.
   Preserve redacted verification output privately. Avoid executing
   suspect binaries or importing a replacement key from the same source.
3. **Determine impact.** Compare the release against the reviewed
   checkout, candidate and signed package reports. Identify the first
   affected build and which artifacts or accounts were exposed.
   Coordinate upstream issues privately with the appropriate maintainers.
4. **Recover.** For key rotation, distribute and confirm the new public
   key fingerprint independently and update the verifier, documentation
   and signing environment together. Rebuild fixed inputs in fresh
   guests, run the complete matrix and publish a new dated revision.
   Preserve existing tags and do not replace files under an old release
   identity.
5. **Disclose.** Coordinate timing, credit and any CVE request with the
   maintainer and reporter. Publish the affected and corrected tags,
   commits and packages, operator actions and remaining limitations in
   a [security advisory](https://github.com/daviduhden/simplex-chat-openbsd/security/advisories).

## Release evidence

The [release evidence page](../development/release-evidence.md) records
completed runs for exact tags. The 2026-12-27 release published four
unsigned amd64 packages and predates the current promise, IPC and
directory changes; it is not current-commit evidence. The
[compatibility guide](../development/compatibility.md) and
[testing guide](../development/testing.md) describe current
requirements, and the [privilege matrix](privilege-matrix.md) summarizes
process-level validation status.
