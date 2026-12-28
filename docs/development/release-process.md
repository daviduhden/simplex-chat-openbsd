# Release process

Releases are rolling distributions of frozen upstream `master` snapshots,
identified by immutable annotated UTC date tags on the validated `main`
commit. Publication requires signed native packages and the complete
amd64 validation matrix. See the
[continuous integration reference](continuous-integration.md) for
workflow inputs, permissions, job graphs and artifact details, and the
[upstream update guide](upstream-updates.md) for snapshot refresh rules.

## Freeze and version

Start on a clean, synchronized `main` checkout and refresh once with
`perl scripts/snapshot.pl --refresh`. Review both modified manifests,
the reported upstream commit times, the submodule check and any Chat
pairing warning. Compare API changes, dependencies, migrations, security
changes, package bounds and Cabal metadata revisions. Save the reported
UTC timestamps with the source manifest record. Check the
[security policy](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/SECURITY.md), version references, manual
options and documentation links.

Extract fresh upstream archives and review every patch. Apply numbered
Cabal revisions first, remove obsolete changes and regenerate remaining
diffs with relative paths, a technical preamble, an `Index:` header per
touched file and deterministic order. Replay both profiles with both
backends from fresh destinations. An offset, fuzz, reversed hunk or
reject blocks release. Run `STRICT_TOOLS=1 sh scripts/check-static.sh`.
Follow the [build overview](../building/overview.md) for replay commands
and the [source manifest guide](../building/source-manifests.md) for
recording snapshot facts.

### Date and revision mapping

| Release identity | Package identity | Rule |
| --- | --- | --- |
| Tag `YYYY-MM-DD` | Version `YYYYMMDD` | First publication on that UTC date |
| Tag `YYYY-MM-DD.1` | Version `YYYYMMDDp1` | Second publication on the same UTC date |
| Tag `YYYY-MM-DD.N` | Version `YYYYMMDDpN` | Later revision on the same UTC date, with `N` starting at 1 |

The tag date is the UTC publication date. The package date in
`sources/versions.tsv` is the single date source checked at publication;
it must match the current UTC day at preflight and again at tag creation
and final publication. The `source-date-epoch` in `sources/versions.tsv`
comes from the newer upstream commit timestamp and normalizes archive
times; it is not the publication date and may differ from it.

After UTC midnight or a tag collision, run
`perl scripts/snapshot.pl --date` to recalculate only the package date
and next unused revision. Commit the change and rebuild all affected
artifacts. Never retarget an existing tag, reuse an abandoned draft's
tag, or publish under an older date. Push `main` without force and
confirm `git rev-parse HEAD` matches `git ls-remote origin
refs/heads/main` before dispatch.

## Full amd64 publication requirements

Publication requires all of the following on the exact reviewed `main`
commit:

- A manual dispatch from `main` with `publish=true`.
- `channel=both` (stable and current) and `backend=both` (SQLite and
  PostgreSQL).
- `architectures=amd64`; hosted arm64 QEMU jobs are diagnostic only and
  cannot publish.
- A fresh toolchain with `diagnostic_toolchain` empty, so builder,
  signing and upstream suite jobs run.
- Successful preflight, toolchain, build, signing, signed lifecycle,
  upstream suites and amd64 validation jobs.
- Sixteen complete native reports for amd64: four suites (lifecycle,
  openbsd, Chat, MQ) for two channels and two backends, with no pending,
  skipped, missing, failed or canceled mandatory case.
- Signed packages matching the exact candidate digests and validation
  reports.
- The current UTC publication date and an unused revision; `rebuild=true`
  only when intentionally publishing new revision of unchanged build
  inputs.

Example publication dispatch:

```sh
gh workflow run native-release.yml --ref main \
    -f publish=true -f architectures=amd64
```

Review signing authorization before dispatch. The workflow signs
candidates even when `publish=false` if `diagnostic_toolchain` is empty.
Package tests are destructive and run only in fresh disposable guests
without production credentials, accounts or data. Never publish an
emulated, simulated or unvalidated arm64 package; native arm64
publication remains pending non-emulated runner and provenance support.
The amd64 full matrix may publish without arm64 infrastructure.

## Signed packages and signing authority

Every new publication requires a signify-signed native package. The
signing jobs run on `main` in the `package-signing` environment after
a separate workflow step validates the unsigned candidate with
`publish.pl --check-candidate`. Only the signing step receives the
unencrypted signify secret from `SIGNIFY_PACKAGE_KEY`; the publish job
has no signing key. `scripts/sign-package.sh` does not run candidate
validation itself; it embeds a gzip signify signature, verifies it
against the pinned public key and updates the package digest.

The embedded signature covers only each native `.tgz` package. The
companion runtime and source tarballs, aggregate checksum manifests and
other release assets are not covered by that embedded signature. The
public key `docs/simplex-openbsd-pkg.pub` accompanies the release; its
expected SHA-256 is
`a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37`.
Operators must authenticate the public key fingerprint independently
before installing it or trusting checksum manifests. Never distribute
intermediate `candidate-*` artifacts; they are unsigned and expire
quickly. Follow the
[signed installation procedure](../getting-started/installation.md)
for verification.

### Signing key rotation and authorization

Restrict the GitHub `package-signing` environment to reviewed `main`
runs. Store the unencrypted signify secret key as `SIGNIFY_PACKAGE_KEY`,
provision it through standard input, never print it and keep an offline
backup. Review changes to signing scripts, checkout inputs, artifact
parsing and workflow actions before pushing.

Changing the signing key requires coordinated updates:

1. Stop trusting the old key if compromise is suspected, and alert
   operators through an independently authenticated channel.
2. Generate the new key, store it in `package-signing` and distribute
   the new public key fingerprint independently of the release assets.
3. Update `docs/simplex-openbsd-pkg.pub`, the pinned fingerprint in
   `scripts/publish.pl`, the signing environment and installation
   documentation together.
4. Build and sign a candidate, verify the new signature and publish a
   new dated revision after the complete matrix passes.

Never commit, log or place a private signing key in a build guest,
artifact, issue or patch. Maintainers must confirm explicit
authorization for each commit, push, dispatch, signing operation, tag and
release; never infer it from an earlier task. Confirm signing
authorization even when `publish=false` with an empty
`diagnostic_toolchain`.

## Publish verification and assets

The publish job consumes signed packages and validation summaries
without the signing key. `scripts/publish.pl` verifies the dispatched
repository, commit, workflow identity, run and successful job steps. It
checks package signatures, aggregate checksums, archive allowlists and
member types/modes, build metadata and commit pins, source/runtime
agreement, resolved plans, linkage reports, SBOM properties and the
exact package digest recorded by lifecycle reports. It revalidates
validation reports for commit, run, architecture, channel, backend,
suite, platform, complete count equality and zero failures, lifecycle
package digest and uniqueness; `.github/ci/report.py` enforces kernel
shape and suite minimum counts before aggregation.

For each selected variant the publication includes five assets:

- the signed native package `.tgz`;
- the package `.tgz.sha256`;
- the variant `.sha256` manifest covering runtime and source archives;
- the runtime `.tar.gz` archive;
- the source `-source.tar.gz` archive.

It also publishes per-variant `.BUILDINFO` and `.cdx.json` inventories,
the public key, `SOURCES.tsv`, `PACKAGES`, `INSTALL.md`, aggregate
`SHA256` and `SHA512`, and `validation-amd64.json` (and
`validation-arm64.json` only if a future native path were supported;
current publication rejects arm64). `INSTALL.md` provides the release
notes: independent-project notice, frozen snapshot versions and commits,
package table, verification and installation commands, asset summary and
known limitations. Release assets and tags are not edited after
publication.

When `rebuild` is false, `publish.pl` compares the latest previous dated
release tag with the dispatched commit across sources, scripts, patches,
manuals, service files, docs, repository maintenance procedures and
indexes, tests, workflows, CI helpers and root README/license (ignoring
only the package line in `sources/versions.tsv`). If no build input changed, it fails with
`No build inputs changed. Explicit rebuild required.` Set
`rebuild=true` only for an intentional new revision of unchanged inputs;
the full build, test, sign, validate and publish sequence still runs.

## Tag and draft creation and recovery

The publish job creates an annotated tag at the dispatched commit only
after all validations pass. The tag carries the author identity from the
commit, a UTC timestamp and title form
`SimpleX Chat & SimpleXMQ for OpenBSD — <tag>`. It then creates a draft
release with `--verify-tag`, downloads every asset from the draft, checks
asset names, sizes and SHA-512 content digests, re-verifies the annotated
tag, checks the UTC date again and publishes the release. Existing
releases, used revisions and superseded revisions are rejected before
tag creation.

If a run is interrupted after tag or draft creation, inspect the draft,
retained tag and run before choosing a new revision. Do not retarget,
delete, overwrite or reuse the tag or draft, and do not replace files
under an old release identity. If publication is incomplete, diagnose
the failure, preserve evidence and publish a corrected release under a
new date or revision after the full matrix passes. Existing tags and
historical assets remain immutable.

## Historical unsigned release of 2026-12-27

The initial `2026-12-27` release published four **unsigned amd64**
packages for 8.0-stable and current with SQLite and PostgreSQL variants.
That release predates the current signing path, expanded upstream test
suites, report validator and expanded XFTP/PostgreSQL probes. The
unsigned exception applies only to those historical files and their
documented verification procedure. Do not retroactively sign, replace,
delete or rewrite them. Do not use the unsigned procedure for a new
release. See [release evidence](release-evidence.md) for its exact
record and limitations.

## Rolling back and rebuilding tags

Do not roll back by rewriting history, moving tags or replacing release
assets. Fix forward in a new dated revision and preserve previous tags
and evidence. If an operator needs an older release, they must restore
matching package, configuration, databases, store logs and file stores
together after review; forward-only service migrations refuse or limit
downgrades, and restoring backups loses later writes. See
[compatibility](compatibility.md) and
[upgrading](../getting-started/upgrading.md).

To rebuild a historical snapshot, use a detached checkout of its verified
annotated tag on an authorized host. Confirm the tag type and peeled
commit, then use the archived sources, matching package repository, OpenBSD
base system, private toolchain and Cabal cache from the original build.
Do not refresh upstream `master`, recalculate the date or edit
`versions.tsv`. Compare plans, linkage, SBOM, source hashes and binary
digests with the original artifacts. Bit-for-bit binary reproducibility
has not been established; document differences and limits. See the
[rebuilding guide](../building/reproducibility.md).
