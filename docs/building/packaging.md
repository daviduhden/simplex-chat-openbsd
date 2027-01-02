# Native packaging

A distribution build produces one archive variant directory per channel,
architecture and storage backend. Native packaging turns the verified
runtime archive into an unsigned OpenBSD package, then signing and fresh
guest checks happen separately. The workflow's [release
process](../development/release-process.md) gates publication; see the
[testing guide](../development/testing.md),
[release evidence](../development/release-evidence.md) and
[installation guide](../getting-started/installation.md) for the
consumer verification path.

## Candidate lifecycle

1. On a matching OpenBSD builder, the unprivileged builder runs
   `scripts/build.pl`. It writes the variant directory with the runtime
   archive, source archive and one SHA-256 manifest for both archives.
   The guest exports only the expected files for the selected target.
   `scripts/GuestExport.pm` creates new output files using the checkout's
   version pins. It drops root and supplementary groups before accessing
   the builder's files. Only regular, singly linked, builder-owned assets
   in builder-owned directories qualify. A failed transfer invalidates
   the entire guest output. Discard it and start with a clean guest.
   This transfer also applies to the compiler bundle and unsigned package.
   All checksum, signing and lifecycle checks remain mandatory.
2. On a disposable packaging guest, the workflow wrapper
   `scripts/package-vm.ksh` runs as root only to require the single
   checksum manifest for the running architecture, copy the variant
   archives into `/home/simplexbuild/package-input/`, and change
   ownership. It then calls `su -l simplexbuild` with a bounded timeout
   to run
   `sh scripts/package-openbsd.sh package-input/<variant> packages`.
   The packaging script itself is always run as the unprivileged builder.
3. `scripts/package-openbsd.sh` writes an **unsigned** native `.tgz` and
   its `.tgz.sha256` manifest into the output directory. The workflow
   uploads this as a short-lived `candidate-*` artifact. Keep candidates
   private and never distribute them.
4. In the manual release workflow, the separate signing job runs on a
   dedicated runner in the protected `package-signing` environment,
   restricted to `main`. It first validates the unsigned candidate set,
   then `scripts/sign-package.sh` receives `SIGNIFY_PACKAGE_KEY` through
   its protected secret, writes the key into a private temporary
   directory, embeds a signify gzip signature with
   `signify-openbsd -zSn`, verifies the signed archive against the pinned
   public key, rewrites `<pkg>.tgz.sha256`, and removes the temporary key
   and signed copy. Never place signing keys in build guests, logs,
   scripts or commits.
5. Fresh disposable OpenBSD guests verify and install signed packages and
   run the destructive lifecycle checks. Publication runs only after the
   full selected validation gate and validates archive contents,
   metadata, signatures, pins, plans, hashes and reports before creating
   the annotated tag and release. QEMU or emulated arm64 reports are
   diagnostic only and never publishable. See the
   [release process](../development/release-process.md) and
   [continuous integration](../development/continuous-integration.md).

For a manual package after a verified build, run from the repository
root on the disposable OpenBSD builder. Keep the output separate so the
variant directory still has one checksum manifest:

```ksh
(
    set -eu
    set -- out/simplex-*-openbsd-*-stable-"$(machine)"-sqlite
    test "$#" -eq 1 && test -d "$1" || exit 1
    sh scripts/package-openbsd.sh "$1" packages
)
```

## Input and runtime archive checks

`scripts/package-openbsd.sh` requires OpenBSD and the tools `sha256`,
`tar`, `pkg_create`, `pkg_info`, `ldd`, `install`, `awk`, `find`, `sort`,
`mktemp`, `tr` and `perl`. Its variant argument must be a directory (not a
link) whose basename matches:

```text
simplex-<YYYYMMDD[pN]>-openbsd-<release>-<stable|current>-<amd64|arm64>-<sqlite|postgresql>
```

The directory must contain exactly one regular, non-symlink `.sha256`
manifest, and the runtime archive must be a regular non-symlink file.
The script runs `sha256 -C` with the manifest against **both** archives
(`<name>.tar.gz` and `<name>-source.tar.gz`) before using the runtime
archive.

It validates the runtime archive listing and metadata before extraction:
members must be relative regular files or directories with safe names,
no duplicates, no control characters or traversal components, no
symlinks/hardlinks/special types, no setuid/setgid/sticky bits, no
group- or world-writable modes, and required entries must exist. The
required runtime members are the three programs, three manual pages, both
`rc.d` scripts, `share/simplex/build-info.txt`,
`share/simplex/licenses.txt`, `share/simplex/LICENSE.haskell-openbsd`
and `share/simplex/LICENSE.simplex-chat-openbsd`.

The script checks four exact lines in `build-info.txt`: `Package`,
`OpenBSD: <release> <channel>`, `Storage backend` and `Architecture`.
It verifies that `machine` equals the variant architecture and `uname -r`
equals the variant release. It parses and validates the channel token in
the variant name and build metadata, but `package-openbsd.sh` does not
independently compare the running kernel's channel with the variant's
channel; the guest channel setup and build workflow supply that context.

The recorded `Source date epoch` from `build-info.txt` must be a decimal
integer. Packaging sets timestamps on staged payload, `DESCR` and `PLIST`
to that value. It computes library dependencies from `ldd` output for all
three programs, rejects unresolved libraries and accepts only `/usr/lib`
or `/usr/local/lib` locations. For `/usr/local/lib`, it queries
`pkg_info -qIE` and `pkg_info -qP` to identify the provider package and
emits `@depend <path>:<stem>-*:<provider>` plus `@wantlib` entries for
shared-library names.

## Package output, naming and contents

The native package name is:

```text
simplex-openbsd-<package-version>-obsd<release-digits>-<channel>-<arch>-<backend>
```

For example, `simplex-openbsd-20270102-obsd80-stable-amd64-sqlite`. The
script scans `ldd` output to derive dependencies, stages a root tree, then
runs `pkg_create` as the unprivileged builder with package architecture
from `machine -a` (`amd64` or `aarch64`), `PORTSDIR=/nonexistent`,
`-L /usr/local -p /usr/local`, `FULLPKGPATH=net/simplex-openbsd`,
comment, description and the generated packing list. The output directory
contains `<pkgname>.tgz` and `<pkgname>.tgz.sha256` (OpenBSD `sha256`
format `SHA256 (<file>) = <digest>`). Staging happens under a lock and
hidden stage directory; existing output files are refused, and
publication renames the two files into place.

The packing list installs files under `/usr/local` and `/etc/rc.d`:

| Path | Mode and packing-list metadata |
| --- | --- |
| `/usr/local/bin/simplex-chat`, `smp-server`, `xftp-server` | `@bin`, owner `root`, group `bin`, mode 755 |
| `/usr/local/man/man1/*.1` for all three programs | `@man`, mode 644 |
| `/usr/local/share/simplex/` directory tree | Directories mode 755, files mode 644 |
| `/etc/rc.d/smp_server`, `/etc/rc.d/xftp_server` | `@rcscript`, mode 755 |

The packing list declares `@cwd /usr/local`, `@owner root`, `@group
bin` and `@conflict simplex-openbsd-*`; variants install the same paths
and cannot coexist. It includes `@depend` and `@wantlib` entries derived
from `ldd`, and no install scripts that create accounts or groups. The
package leaves account creation, keys, configuration and service
activation to the administrator. The script rejects unresolved libraries
and derives package dependencies from `ldd`; `scripts/build.pl` and
`scripts/publish.pl` enforce the per-backend linkage contracts described
in [dependencies](dependencies.md).

## Runtime and source archive contents

The runtime archive contains:

- the three executables under `bin/`;
- three manual pages in the runtime `man` directory, under `man1`;
- executable service scripts under `rc.d/`;
- `share/simplex/` with `build-info.txt`, `licenses.txt`, `README.md`,
  `LICENSE.simplex-chat`, `LICENSE.simplexmq-chat`,
  `LICENSE.simplexmq`, `LICENSE.haskell-openbsd`,
  `LICENSE.simplex-chat-openbsd`, `chat.tsv`, `mq.tsv`,
  `postgresql.tsv`, `plans/chat.json`, `plans/mq.json`,
  `sbom.cdx.json`, `<program>.ldd`, `<program>.version` and the bundled
  `docs/` directory.

The `-source.tar.gz` archive contains the prepared `chat/` and `mq/`
trees, the original digest-addressed `downloads/` cache, `plans/`,
`build-info/`, `hackage/chat/` and `hackage/mq/` tarballs with
`SHA256SUMS`, `sources/`, `patches/`, `scripts/`, `tests/`, `man/`,
`rc.d/`, `docs/`, root README, repository instruction files and root
`LICENSE`. Prepared trees include applied patches, installed
`network/include/HsNetworkConfig.h` and `unix-time/cbits/config.h`,
generated `main/cabal.project.local` and `GitCommit.hs`. The source
bundle omits `.github/` workflow definitions and private skill
directories, so static checks that inspect those paths need a full checkout.

`build-info.txt` records the distribution commit, independent Chat and
MQ pins, package version, toolchain inputs, OpenBSD release/channel,
architecture, kernel, backend, selected native package versions, build
jobs, source epoch, Hackage manifest digests and workflow identity.
`scripts/build-sbom.pl` generates a deterministic CycloneDX 1.4 JSON
document from the selected source manifests and unique packages in both
resolved Cabal plans. It records source-level provenance and plan
components, the source epoch as timestamp, package version, artifact
label and storage backend. It is an inventory, not a legal review or build
attestation. Review license obligations for linked packages and vendored C
libraries separately.

## Publication handoff

`scripts/publish.pl` validates the complete selected set from `out/`
after the build, signing and fresh-guest tests. It recomputes both archive
hashes and the package manifest hash, checks the package payload against
the runtime archive file by file, verifies allowlisted runtime/source
members, metadata, plan copies, SBOM, linkage reports, source pins,
`haskell-openbsd` agreement, index state, Hackage and download digests,
and package naming/architecture. For publication it also verifies the
signature against the pinned public key, requires complete channel and
backend coverage, checks every selected architecture's validation report
set, and rejects emulated arm64 reports. Never distribute an unsigned
candidate or assemble a partial release by hand. Follow the
[release process](../development/release-process.md) for dates, tags,
signing authorization and draft verification, and see the
[installation guide](../getting-started/installation.md) for consumer
trust checks.
