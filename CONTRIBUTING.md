# Contributing to simplex-chat-openbsd

Start with the [guide index](docs/README.md). Contributions may be
written with or without AI assistance. No disclosure is required.
Contributors are responsible for testing their work, reviewing the
result and preserving the project's security and licensing obligations.

For a vulnerability, follow the [private reporting policy](.github/SECURITY.md).
Keep keys, invitations, credentials, personal messages and live database
contents out of patches, public reports and logs.

## Scope a change

Describe the problem, expected behavior, affected platforms and storage
variants. Identify migration, recovery and security implications. Keep
unrelated edits separate and use US English for prose, comments and
diagnostics. Use portable Perl and sh, or OpenBSD ksh where the script
requires it. Write manuals using [mdoc(7)](https://man.openbsd.org/mdoc.7).

- Keep builds independent of Ports recipes. Preserve distinct Chat,
  vendored MQ and standalone MQ inputs. Review full commits, archive
  digests and numbered Hackage revisions before changing a patch.
- Read the [patch conventions](docs/openbsd-patches.md) and
  [build guide](docs/building.md). Replay both profiles with both
  backends from clean trees. Reject offsets, fuzz and rejects.
- Review the [security model](docs/security.md) and
  [privilege matrix](docs/privilege-separation.md) for new file,
  descriptor, network or process requirements. Explain any added access.
- Keep repository workflows manual. Pin external actions to immutable
  commits. Reserve write access for explicit release publication.

## Check the result

Run the following from the repository root. The first command only
checks documentation. The full static check also runs script regression
tests. Strict mode requires the external tools listed in
[check-static.sh](scripts/check-static.sh).

```sh
perl scripts/check-docs.pl
STRICT_TOOLS=1 sh scripts/check-static.sh
```

The offline documentation checker covers relative links, heading anchors,
tables, code fences, the guide index, selected versions and the package
documentation list. Review the option lists in [check-docs.pl](scripts/check-docs.pl)
against the pinned parsers when command interfaces change. Check manual
syntax with `mandoc -Tlint -W warning man/*.1`. Review external links and
command behavior separately.

For source or patch changes, populate a digest-addressed cache first.
Set `cache` to its absolute path. This example creates fresh destinations
and replays the application patches without network access.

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

For compiler changes, replay the [bootstrap inputs](docs/bootstrap.md)
and [toolchain](docs/toolchain.md) independently. For functional changes,
extend the [test inventory](docs/test-inventory.md) and use
[disposable OpenBSD systems](docs/native-validation.md). Record the
commit, commands, platforms, results and remaining gaps. Never treat a
syntax check or a previous release as validation of new binaries.

## Prepare a review

Update guides, manual pages and examples affected by the change. Check
the documentation and artifact lists in [publish.pl](scripts/publish.pl).
Keep the root [license](LICENSE) and upstream notices in both bundles.
Review the obligations for vendored C libraries and linked Haskell
packages against the actual Cabal plans. Exclude generated outputs,
temporary logs, caches and secrets. Review the diff before submission.
See the [release process](docs/release.md) for distribution criteria.
