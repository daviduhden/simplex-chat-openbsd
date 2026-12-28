# Release policy

Human procedures live in
[release process](../docs/development/release-process.md),
[packaging](../docs/building/packaging.md) and
[release evidence](../docs/development/release-evidence.md). This file
states nonnegotiable release rules for agents.

## Rolling date versions and tags

- Releases are rolling snapshots of the frozen inputs on `main`. Freeze
  both upstream master pins once, review compatibility, record overrides
  and build from that revision.
- The first tag for a UTC date is `YYYY-MM-DD` on the validated `main`
  commit; its package version is `YYYYMMDD`. A second revision the same
  UTC date uses tag `YYYY-MM-DD.1` and package version `YYYYMMDDp1`.
  Subsequent revisions increment the suffix.
- Use immutable annotated UTC date tags only on the validated `main`
  commit. Preview versions with `perl scripts/snapshot.pl --next` and
  recalculate only the date with `perl scripts/snapshot.pl --date` after
  midnight or a tag collision. Rebuild all affected artifacts for the new
  date or revision.
- Never retarget, reuse, delete, overwrite or force-push a tag. Never
  reuse an abandoned draft's tag. A draft or reserved tag is not
  permission to publish or replace it. No release branches, force pushes
  or rewritten history. Work on `main` only.
- The source epoch comes from the newer upstream commit and is separate
  from the publication date. Upstream versions remain independent of the
  package date.

## Publication gates

- Publication requires an explicit `publish=true` dispatch of
  `native-release.yml` from `main` with `channel=both`, `backend=both`,
  `architectures=amd64`, empty `diagnostic_toolchain`, fresh toolchain and
  all applicable validation reports. See
  [github-actions.md](github-actions.md).
- Validate amd64 first. An amd64 full-matrix release may publish when
  native arm64 infrastructure is unavailable. It does not require arm64
  reports.
- Never publish simulated, emulated or unvalidated arm64 packages. QEMU
  or emulated arm64 results are diagnostic only; the publication preflight
  rejects `architectures=both`.
- Native arm64 publication requires non-emulated validation on an
  authorized host, report provenance and reviewed runner and workflow
  support. The current workflow does not implement that path and remains
  pending. Never weaken the rejection or substitute other evidence.
- Rebuild rules: `rebuild=true` is only for a new revision with unchanged
  build inputs. Never publish an old date tag with new inputs or mix
  revisions, channels, backends, architectures or toolchains in one
  release. Never combine partial or canceled runs.

## Signing

- Signing is required for release packages. Bind signed packages to one
  validated commit and verify the signature against the pinned public
  key.
- Signing authorization is required even when `publish=false` and
  `diagnostic_toolchain` is empty, because that configuration still runs
  signing for candidates. With `architectures=both`, `sign-arm64` also
  signs QEMU candidates even though publication later rejects them.
- Keep signing keys outside builds, guests, logs and commits. Never
  print, echo or expose `SIGNIFY_PACKAGE_KEY`. Never distribute
  intermediate `candidate-*` artifacts.
- Changing the key requires updating the pinned public key, fingerprint,
  installation instructions, `scripts/publish.pl` and documentation checks.

## Evidence verification

- Check every download, size, digest, allowlist, type, mode, metadata
  field, commit pin, plan and cross-variant manifest with
  `scripts/publish.pl` before public distribution.
- Verify local, remote, dispatched, manifest and annotated tag SHAs. The
  dispatched SHA must match `main` and the tagged validated commit.
- Require complete validation summaries with zero failed, skipped,
  pending, missing or unexpected cases. Never use filtered diagnostics,
  partial matrices or reused compilers as release evidence.
- Never infer authorization from an earlier task, existing run, tag or
  draft. If any gate or authorization is missing, stop and report the
  stage and reason publication remains blocked.
