# Rolling release runbook

## Freeze the inputs

Start on a clean, synchronized main checkout. Run `perl scripts/snapshot.pl
--refresh` once. It compares Git and GitHub master refs, downloads by full
commit, computes SHA-256, reads both Cabal files and checks the dependency
declared by Chat. Save the reported UTC timestamps in the source reviews.
If the MQ pins diverge, review both explicitly before editing the independent
manifests. Check every submodule against the Git tree at the frozen SHA.
Review Cabal constraints, index states, dependencies and security changes.
Update .github/SECURITY.md and the manual links.

Extract each archive into its own fresh temporary directory. Apply numbered
Cabal revisions first. Review each patch, remove obsolete changes and
regenerate remaining diffs with `diff -up`, a short rationale and an Index
header. Replay both profiles and both backends as described in the README.
A reversed patch, offset, fuzz or reject blocks release. Run
`STRICT_TOOLS=1 sh scripts/check-static.sh`.

## Build and validate

The first daily tag is YYYY-MM-DD and the package version is YYYYMMDD.
Revision .1 maps to p1, .2 to p2 and so on. The source epoch comes from
the newer upstream commit. Use `perl scripts/snapshot.pl --date` to
recalculate only the UTC date and next unused revision after midnight or
a tag collision. Commit and rebuild all affected artifacts. Never retarget
an existing tag or reuse an abandoned draft's tag.

Push main without force. Compare `git rev-parse HEAD` with
`git ls-remote origin refs/heads/main`. Dispatch only from main.

```sh
gh workflow run native-release.yml --ref main -f publish=false
gh run list --workflow native-release.yml --limit 5
gh run watch RUN_ID --exit-status
gh run view RUN_ID --json headSha,conclusion,jobs
gh run download RUN_ID --pattern 'simplex-openbsd-*' --dir out
```

Replace RUN_ID with the returned run number. Each disposable amd64 guest
builds against the matching private toolchain. Package tests are destructive
and require a fresh VM with no production credentials, accounts or data.
Never run them on a deployed system. Compare results with
[native validation](native-validation.md). Diagnose failures using
`gh run view RUN_ID --log-failed` and the complete job logs. Commit fixes
to main and dispatch again. Never mix revisions or infer arm64 results.

## Architecture gates

Full runs use both channels and both storage variants. The preflight
verifies the source archives and applies the patches. Each architecture
builds its own private compiler per channel and shares it only within
the run. Each [upstream suite](test-inventory.md) runs in its own guest.
The signed package lifecycle runs separately. The aggregation job
requires 16 complete reports per architecture, with no pending or skipped
mandatory cases. Inspect the JSON, JUnit and raw log artifacts on failure.
A partial dispatch is for amd64 diagnosis only.

The arm64 compiler jobs depend on the complete amd64 gate. Hosted
arm64 uses OpenBSD inside QEMU on x86_64. This is CPU emulation.
Treat hosted job timeouts as blockers. Never combine partial runs or
replace the arm64 results with Linux tests. The release job requires
both gates and publishes their validation summaries alongside the packages.

## Package signing

Restrict the GitHub environment `package-signing` to the main branch.
Store the unencrypted signify secret key as its `SIGNIFY_PACKAGE_KEY`
secret. Use standard input for provisioning and never print the key.
Keep an offline backup. Review changes to the signing workflow and
scripts before pushing to main. Changing the key also requires updating
the pinned public key, its fingerprint and the installation instructions.

Every non-diagnostic dispatch signs the native packages, even with
`publish=false`. A separate runner checks the candidate archives,
embeds a signify gzip signature, verifies it against the pinned key and
updates the package digest. Only that step receives the secret. Fresh
OpenBSD guests verify and install the signed packages before the service
tests. Never distribute the intermediate `candidate-*` artifacts.
The public key accompanies the release. The signature covers each
native package, not the separate tarballs or aggregate checksum files.

## Publish

Use the explicit `publish=true` input for a release build. It repeats
the build and test matrix. Only the release job receives write access.
It checks the source, runtime and package digests, the workflow identity,
the UTC date and unused revision, then creates the annotated tag at the
dispatched SHA. It verifies a new draft by downloading every asset before
publication. If interrupted, inspect the draft and retained tag before
selecting a new revision. Confirm the public URL and download hashes.

Rebuild a historical snapshot in a detached checkout of its verified tag
on an authorized host. Use the archived sources, matching package repository,
base system, private toolchain and Cabal cache. Do not refresh master or
change versions.tsv. See [reproducibility](reproducibility.md) for limitations.

## Shorter diagnostic runs

For a failure after toolchain validation, set `diagnostic_toolchain` to
the previous completed manual native run ID. The build job checks the
workflow, main ancestry, successful per-channel compiler job and unchanged
compiler inputs. It downloads only that toolchain, verifies the archive,
and validates the restored compiler in a fresh guest. This mode cannot
publish. Leave the field empty for release builds. The `channel` and
`backend` choices default to both values. Select a smaller matrix to
isolate failures. Set `rebuild` only for an intentional new revision of
otherwise unchanged build inputs.
