# Contributing to simplex-chat-openbsd

Start with the [documentation index](docs/README.md) and the detailed
[contributor guide](docs/development/contributing.md). Contributions may
be written with or without AI assistance. Contributors remain
responsible for testing, review, security and licensing; do not add an
AI tool or service as a Git author, coauthor or trailer.

For a vulnerability, follow the [private reporting policy](.github/SECURITY.md).
Keep keys, invitations, credentials, personal messages and live database
contents out of patches, public reports and logs.

## Scope a change

Describe the problem, expected behavior, affected platforms and storage
variants. Identify migration, recovery and security implications. Keep
unrelated edits separate, work on `main` without release branches or
history rewriting, and use US English for prose, comments and
diagnostics. Use portable Perl and sh, or OpenBSD ksh where required.
Write manuals using [mdoc(7)](https://man.openbsd.org/mdoc.7).

- Keep builds independent of Ports recipes. Preserve distinct Chat,
  vendored MQ and standalone MQ inputs. Review full commits, archive
  digests and numbered Hackage revisions before changing a patch.
- Read the [patch guide](docs/building/patches.md) and
  [build overview](docs/building/overview.md). Replay Chat and MQ with
  both storage backends from clean trees. Reject offsets, fuzz and
  rejects.
- Review the [threat model](docs/security/threat-model.md),
  [sandboxing guide](docs/security/sandboxing.md) and
  [privilege matrix](docs/security/privilege-matrix.md) for new files,
  descriptors, network operations or processes. Explain any added access.
- Keep repository workflows manual and action pins immutable. Reserve
  write access and signing credentials for explicit, authorized release
  work. Never infer publication, signing or tagging authorization from an
  earlier task.

## Check the result

Run these commands from a full repository checkout. The first checks
documentation only. The second runs static checks and script regression
tests; strict mode requires the tools listed in
[check-static.sh](scripts/check-static.sh).

```sh
perl scripts/check-docs.pl
STRICT_TOOLS=1 sh scripts/check-static.sh
mandoc -Tlint -W warning man/*.1
git diff --check
```

The documentation checker covers recursive guide discovery, internal
links and heading anchors, tables, code fences, version synchronization,
manual option lists, mdoc structure, skills and public documentation
allowlists. Review the option lists in
[check-docs.pl](scripts/check-docs.pl) when command interfaces change.
External links and command behavior still require review.

For source or patch changes, populate a digest-addressed cache first and
set `cache` to its absolute path. This example creates fresh
destinations and replays the application patches without network
access.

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

For compiler changes, replay the
[bootstrap inputs](docs/building/bootstrap.md) and
[toolchain](docs/building/toolchain.md) independently. For functional
changes, update the [testing guide](docs/development/testing.md) and
run native checks only on disposable OpenBSD systems or authorized
manual workflows. Record the commit, commands, platforms, results and
remaining gaps. Static checks and previous releases do not validate new
binaries.

## Documentation and review

Update human guides, manual pages, examples and any repository
procedures affected by a change. Keep agent-facing instructions separate
from human documentation, avoid references to earlier work sessions and
preserve historical release evidence. Check documentation links and
the bundled documentation list in [publish.pl](scripts/publish.pl).

Keep the root [license](LICENSE) and upstream notices in runtime and
source bundles. Review obligations for vendored C libraries and linked
Haskell packages against the Cabal plans. Exclude generated outputs,
temporary logs, caches and secrets. Review the complete diff before
submission. See the [release process](docs/development/release-process.md)
for distribution criteria.
