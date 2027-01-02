---
name: simplex-distribution
description: Review native packaging or prepare an explicitly authorized rolling release.
---

# Distribution

Bind verified packages to one validated commit. Read the release process,
packaging and release-evidence guides and confirm which mutations the
current user request authorizes.

## Objective

Review package contents, signing and publication gates, or prepare and
verify an explicitly authorized rolling release without weakening
integrity checks or exposing signing material.

## When to use

Use for changes to packaging, bundle contents, SBOM, manifests, signing,
publication scripts or workflows, version and tag handling, or when
asked to verify, package, sign or publish a rolling snapshot.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the release and GitHub Actions policies.
- Read the [release process](../../../docs/development/release-process.md),
  [packaging](../../../docs/building/packaging.md),
  [release evidence](../../../docs/development/release-evidence.md) and
  [compatibility](../../../docs/development/compatibility.md) guides.
- Confirm the current authorization, branch `main`, clean inputs and
  signing authorization. Signing authorization is required even when
  `publish=false` and `diagnostic_toolchain` is empty.
- Confirm which inputs are frozen and which commit and tag are validated.

## Relevant files

- `scripts/package-openbsd.sh`, `scripts/package-vm.ksh`, `scripts/GuestExport.pm`,
  `scripts/sign-package.sh`, `scripts/build-sbom.pl`,
  `scripts/publish.pl`, `scripts/snapshot.pl`.
- `rc.d/`, `man/`, `docs/`, `LICENSE`, `sources/*.tsv`,
  `sources/versions.tsv` and pinned public key material.
- `.github/workflows/native-release.yml`, `.github/ci/report.py`,
  release assets in `out/` and downloaded validation reports.

## Procedure

1. Check `scripts/package-openbsd.sh`, the packing list, service files,
   login class guidance, library providers and `scripts/publish.pl`
   allowlists. Preserve the BSD-3-Clause license, third-party notices,
   plans, SBOM, pinned `haskell-openbsd` provenance and source/runtime
   bundle correspondence. Static inventories are not legal review.
   Normalize timestamps with the recorded source epoch.
2. Verify independent offline inputs. `SIMPLEX_OFFLINE=1` requires a
   populated `SIMPLEX_CABAL_CACHE` and source cache. Never mix target
   archives, compiler prefixes or commit evidence. Never distribute
   intermediate `candidate-*` artifacts.
   Match guest exports to the pinned versions before the account change.
   Open inputs only as the builder. Discard all outputs on export failure.
3. Use `perl scripts/snapshot.pl --next` to preview the version. Require
   immutable action pins, `workflow_dispatch` only and write permission
   only in publication. Never expose signing material to guests. Check
   the signed digest against the lifecycle report.
4. Only with explicit authority, use the publication workflow after full
   amd64 validation. An amd64 full-matrix release does not require arm64
   infrastructure. Never publish QEMU or emulated arm64 packages; native
   arm64 publication requires non-emulated validation on an authorized
   host and reviewed native runner and provenance support that the
   current workflow does not yet implement.
5. Verify local, remote, dispatched, manifest and annotated tag SHAs.
   Use a UTC YYYY-MM-DD tag with optional .N revision on `main`. Rebuild
   on rollover. Check tag uniqueness and never reuse or overwrite an
   existing tag or draft.

## Restrictions

- No local compile, VM boot, guest execution, native tests or destructive
  package lifecycle tests on the development host.
- Do not commit, push, tag, dispatch, sign or publish without explicit
  current authorization. Never infer authorization from earlier tasks,
  existing drafts or the user's general intent.
- Never print, expose or commit signing keys, `SIGNIFY_PACKAGE_KEY` or
  other secrets. Never weaken signature, digest or allowlist checks.
- Keep workflow triggers manual with `workflow_dispatch` only. Use
  parallel subagents with disjoint ownership and independent review for
  signing, release or packaging changes.

## Checks

- Run `STRICT_TOOLS=1 sh scripts/check-static.sh`,
  `perl scripts/check-docs.pl`, `perl scripts/check-manifests.pl`,
  `mandoc -Tlint -W warning man/*.1`
  when relevant, and `git diff --check` before finishing.
- For live inspection, use read-only `gh` commands such as
  `gh run view` and `gh release view`. Do not trigger, cancel or approve
  workflows without current authority.
- Verify downloads, sizes, digests, allowlists, metadata, commit pins,
  plans and report sets before public distribution.

## Acceptance criteria

A draft or reserved tag is not permission to overwrite it. Check every
download, size and digest before public distribution. Never release a
partial matrix or an emulated arm64 package. Signing is required and
authorization must cover it before dispatch. Amd64 validation must cover
both channels and both backends with no failed, skipped, pending,
missing or unexpected cases. Return the URL and checksums only for
verified assets, or the stage and reason publication remains blocked.

## Common failures

- Signing or candidate artifacts are produced by a partial `publish=false`
  run without explicit signing authorization, or keys leak into logs,
  guests or commits.
- A tag is retargeted, reused after an abandoned draft or created on an
  unvalidated commit or off `main`.
- Package contents omit notices, plans, SBOM or pinned provenance, or
  timestamps differ from the recorded source epoch.
- Emulated arm64 artifacts are treated as publishable or publication is
  attempted with `architectures=both`.

## Expected result

Return either the verified release URL, tag, commit and checksums for
publishable assets, or the blocked stage, exact reason and evidence
needed. List packaging files reviewed, checks actually run, authorization
used and any pending validation.
