# Contributing to simplex-chat-openbsd

Start with the [documentation index](../README.md). This repository builds
independent OpenBSD packages from frozen SimpleX Chat and SimpleXMQ
sources without Ports recipes. Contributions may be written with or without
AI assistance; no disclosure is required. Contributors remain responsible
for testing, review, security and licensing. Do not add an AI tool or
service as a Git author, coauthor or trailer.

For a vulnerability, follow the
[private reporting policy](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/SECURITY.md). Keep keys,
invitations, credentials, personal messages and live database contents out
of patches, public reports, shells and logs.

## Scope a change

Describe the problem, expected behavior, affected OpenBSD channels,
architectures and storage variants. Identify migration, recovery, operational
and security implications. Keep unrelated edits separate. Use US English
for prose, comments and diagnostics. Use portable Perl and `sh`, or OpenBSD
`ksh` where a script requires it. Write manual pages in
[mdoc(7)](https://man.openbsd.org/mdoc.7).

Keep builds independent of Ports recipes. Preserve distinct SimpleX Chat,
vendored SimpleXMQ and standalone SimpleXMQ inputs. Review full commits,
archive digests, numbered Hackage revisions and Cabal metadata revisions
before changing a source pin or patch. See the
[source manifest guide](../building/source-manifests.md).

## Work on main

- Work on `main` only. Do not create release branches or long-lived
  maintenance branches.
- Do not force-push, rebase shared history, rewrite commits or replace
  published tags or drafts.
- Use the configured Git identity unchanged. Never add another tool,
  service or person as author, coauthor or trailer.
- Make small, coherent US English commits only when authorized. Commit,
  push, workflow dispatch, signing, tagging and publication each require
  explicit authorization; never infer permission from an earlier task.
- Preserve unrelated working-tree edits and historical release records.
- Keep release tags immutable annotated UTC date tags on the validated
  `main` commit. Never retarget, reuse, delete or overwrite a tag or draft.

## Patch conventions

Read the [patch guide](../building/patches.md) before changing patches.
Every patch is a unified diff with relative paths, a short technical
preamble, an `Index:` header for each touched file and deterministic
application order. Replay must succeed with zero offset and zero fuzz.
Remove obsolete changes instead of carrying unnecessary diffs, and
regenerate remaining changes with `diff -up`.

Mirror shared SimpleXMQ changes in the Chat vendored copy and the
standalone MQ series; only the standalone Cabal project patch normally
differs. Keep hand-written configure headers in their source locations.
Reject reversed hunks, offsets, fuzz, rejects and `.rej` or `.orig`
residue. Review generated `cabal.project.local`, `GitCommit.hs` and
installed headers after replay.

## Security review checklist

Review the [threat model](../security/threat-model.md),
[sandboxing guide](../security/sandboxing.md),
[privilege matrix](../security/privilege-matrix.md) and
[supply-chain guide](../security/supply-chain.md) for every change to
files, descriptors, network operations, processes, credentials or build
inputs.

- Never weaken `pledge(2)`, `unveil(2)`, privilege separation or integrity
  checks. Do not add `exec` or `error` promises. Avoid `proc`,
  `prot_exec`, `id`, `chown`, `getpw`, `dpath`, `fattr` and `flock`
  without a documented, reviewed phase-specific need. The transient
  `prot_exec` promise is limited to the freshly executed XFTP worker
  startup image.
- Preserve exact configuration and credential unveil rules, read-only and
  writable overlap rejection, set-ID execution rejection, XFTP store
  ownership and mode checks, symlink rejection, fail-closed behavior with
  no direct-access fallback and orderly worker reaping.
- Keep XFTP privilege separation experimental, opt-in through
  `SIMPLEX_PRIVSEP=1` and disabled by default. Do not claim native
  behavior from static inspection.
- Keep signing keys outside builds, guests, logs, patches and commits.
  Supply the signer secret only to the dedicated signing step. Never
  print or commit key material, credentials or live data.
- Keep repository workflows manual with `workflow_dispatch` only. Pin
  external actions to immutable commits. Keep default permissions
  read-only, restrict signing to reviewed `main` runs and reserve
  `contents: write` for explicit publication.
- Review dependency, action and patch updates against exact commits,
  digests and licenses. Explain any added path, descriptor, network or
  process access in the change description.

## Sources, patches, toolchain and tests

Source manifests in `sources/` freeze full commits and archive SHA-256
digests. Keep Chat's vendored MQ record and the standalone MQ record
reviewed together even when upstream Chat names another MQ tag. Keep the
`haskell-openbsd` commit, digest and version identical in both profiles.
The private toolchain is built from reviewed pins; follow the
[toolchain guide](../building/toolchain.md) and
[bootstrap guide](../building/bootstrap.md) for compiler or
cabal-install changes.

For source or patch changes, replay Chat and standalone MQ with both
SQLite and PostgreSQL from fresh destinations. Review
[offline builds](../building/offline-builds.md) and
[reproducibility](../building/reproducibility.md) when caches or replay
behavior change.

Update the [testing guide](testing.md) when suites, fixtures, probes,
coverage or exclusions change. Builds and native tests belong on
authorized OpenBSD hosts or manually dispatched workflow runs, not on a
developer workstation. Use disposable guests without production
credentials, accounts or data. Record the commit, commands, platforms,
results, skipped cases and remaining gaps. Static checks and earlier
releases do not validate new binaries; the exact commit requires native
evidence before publication. See the
[continuous integration reference](continuous-integration.md) for
workflow-specific behavior.

## Documentation

Update human guides, manual pages, examples and procedures affected by a
change. Keep historical release evidence intact and clearly dated.
Correct documentation that becomes inaccurate; leave correct material
alone. Do not expose internal operating procedures in human guides.

Documentation uses one H1 per page, US English, concise paragraphs, valid
Markdown tables, language tags on code fences and relative links within
the repository. Manual pages use mdoc and must match implemented options
and behavior. Keep the documentation index, bundled documentation list
and artifact lists in `scripts/publish.pl`, `scripts/build.pl` and
`scripts/check-docs.pl` synchronized with documentation additions or
moves. Review option lists in `scripts/check-docs.pl` when command
interfaces change.

## Validation commands

Run these commands from a full repository checkout:

```sh
perl scripts/check-docs.pl
STRICT_TOOLS=1 sh scripts/check-static.sh
mandoc -Tlint -W warning man/*.1
git diff --check
```

The offline documentation checker validates relative links, heading
anchors, tables, code fences, selected versions, manual options and
documentation lists. The full static check runs repository script and
manifest tests; strict mode requires the tools listed in
`scripts/check-static.sh`. Review external links and command behavior
separately.

For source or patch changes, populate a digest-addressed cache and replay
both profiles and both backends from new destinations:

```sh
(
    set -eu
    : "${cache:?Set cache to the source cache directory}"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    for backend in sqlite postgresql; do
        for profile in chat mq; do
            SOURCE_OFFLINE=1 perl scripts/prepare-sources.pl \
                "$profile" "$work/$profile-$backend" "$cache" "$backend"
        done
    done
)
```

For compiler changes, replay toolchain preparation for each target and
validate the restored prefix independently. Record native results only
from an authorized host or manual workflow.

## Maintainer authorization and signing

Maintainers must confirm authorization for each operation that changes
shared state: pushing `main`, dispatching a workflow, signing a candidate,
creating a tag and publishing a release. Do not infer authorization from
an earlier task. Confirm signing authorization even when `publish=false`
if `diagnostic_toolchain` is empty, because the current workflow signs
candidates in that mode.

The `package-signing` environment is restricted to reviewed `main` runs.
Its unencrypted signify secret supplies only the signing step and must be
backed up offline. Restrict the environment, review workflow and signing
script changes before pushing, and rotate the key with coordinated public
key and fingerprint updates. Never publish emulated, simulated or
unvalidated arm64 packages. Publication requires the complete amd64
matrix on the exact `main` commit; native arm64 publication remains
pending non-emulated validation and workflow provenance support. See the
[release process](release-process.md) for distribution criteria and
signing details.

## Prepare a review

1. Update affected guides, manuals, examples and reference pages.
2. Update tests and the testing guide for behavioral changes.
3. Check license and upstream notices in runtime and source bundles.
   Review vendored C library and linked Haskell package obligations against
   the resolved Cabal plans.
4. Keep generated outputs, temporary logs, caches, keys and secrets out of
   the change.
5. Run the validation commands, review the complete diff and record
   unresolved blockers and pending native checks.
6. Request independent review for significant, security-sensitive or
   release-related changes before integration.
