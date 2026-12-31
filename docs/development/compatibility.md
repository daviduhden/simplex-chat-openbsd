# Compatibility and validation scope

This page explains what the platform, architecture and storage matrix
means and distinguishes the historical unsigned `2026-12-27` release
from the current frozen `main` snapshot and later dated releases. See the
[supported platforms table](../reference/supported-platforms.md) for the
compact matrix and the
[installation guide](../getting-started/installation.md) for package
selection and verification.

## Status meanings

| Status | Meaning |
| --- | --- |
| Built | A native build completed for that OpenBSD channel, architecture and storage backend. Build success alone does not prove runtime behavior. |
| Functional | Native tests or lifecycle checks passed on the exact commit and target. The report records the run, kernel, architecture, backend and package digest. |
| Published | Release assets for that exact build are available at a dated tag. New publications require the full amd64 matrix and signed packages; the historical unsigned `2026-12-27` exception is described below. |
| Signed | The native package carries an embedded signify signature that verifies against the pinned public key. Other archive assets are not covered by that embedded signature. |
| Emulated | The target ran under CPU emulation such as hosted QEMU arm64. Emulated output is diagnostic only and cannot be published. |
| Unverified | No accepted native evidence exists for that platform, architecture or backend. Do not infer support from another target. |

The `2026-12-27` results are historical and describe only that tag.
Current `main` code, later OpenBSD-current snapshots and expanded suites
are not certified by that run. Current-commit-required validation is
explained in the [testing guide](testing.md).

## Historical unsigned release: 2026-12-27

The first release published four **unsigned amd64** packages before the
current signed publication path and expanded validation gates.

| OpenBSD | Architecture | Storage | Built | Functional checks | Published binaries |
| --- | --- | --- | --- | --- | --- |
| 8.0-stable | amd64 | SQLite/SQLCipher | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| 8.0-stable | amd64 | PostgreSQL | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| current | amd64 | SQLite/SQLCipher | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| current | amd64 | PostgreSQL | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| 8.0-stable | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| 8.0-stable | arm64 | PostgreSQL | Unverified | Unverified | None |
| current | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| current | arm64 | PostgreSQL | Unverified | Unverified | None |

The release packages used package version `20261227`, Chat 7.2.0.1 and
SimpleXMQ 7.2.0.2. The jobs checked installation, versions, linkage,
private service directories, service confinement, local message and
file-transfer behavior, restart and removal. They did not include
signing, complete upstream suites or arm64 results. See
[release evidence](release-evidence.md) for exact commits, digests and
limits. The historical unsigned verification procedure applies only to
those four files; a new release requires the signed workflow.

## Current frozen snapshot

`main` carries the current frozen snapshot for package version
`20261231` and source epoch `1798734832`: SimpleX Chat `7.2.0.1` at
`e016808e7f5cab2f2856979b4e67a62f17122d26`, SimpleXMQ `7.2.2.0` at
`cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`, `haskell-openbsd` `3.0.0`
at `d081b2444b95a6536bc894b39dd61083e94bf340`, GHC `9.14.2` and
cabal-install `3.16.1.0`. The manifests pin Hackage index state
`2026-11-28T00:00:00Z`. It retains report opt-in, webhook trust-store
unveiling and migration `20261225_operator_reports`, and adds no new
SQL migration, schema file, wire protocol version or runtime INI
option. SimpleXMQ switches to `SizedBuilder` encoding (`smpEncode` and
`strEncode` return builders; `smpEncodeBytes` and `strEncodeBytes`
return bytes), adds an internal `ntruprime` library, statement caching
through `DBOpts.cacheStatements` and `DB.Connection.statements`, and
metadata-preserving SQLite migration backups. Chat adapts to the
builder API, statement cache, batched chat-list/current-member SQL and
updated query plans. The updated `direct-sqlcipher` pin adds
`cbits/direct-sqlcipher.c`, which OpenBSD `+systemlib` builds do not
compile, and the new `base64-bytestring` fork provides `encodeInto`.

Published status, downloadable packages and native validation summaries for
this snapshot are recorded in the dated release notes and validation JSON
at [Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest).
Until complete matching reports exist for the exact commit, do not treat
static checks, patch replay, a previous release or diagnostic runs as
validation of current `main`; arm64 remains unverified without
non-emulated native evidence. See the [source manifest guide](../building/source-manifests.md)
and [upstream update guide](upstream-updates.md).

## OpenBSD-current ABI caveat

OpenBSD-current is a moving snapshot. The `current` packages target the
exact kernel and shared-library set recorded in `.BUILDINFO`, linkage
reports and version reports. A newer current snapshot can change a
library ABI, and package startup can fail with an unavailable library or
unexpected compatibility problem. Compare `machine`, `uname -r`,
`sysctl -n kern.version` and `pkg_info -a` with the package metadata
before installing, and keep matching package repositories and
installation media for a historical rebuild. Stable 8.0 and current are
separate channels even if their release numbers look similar.

## Storage backend linkage

The installed variant is fixed at build time. Both variants install the
same paths and conflict, so install only one.

| Variant | Chat | Standalone SMP and XFTP |
| --- | --- | --- |
| SQLite | Local SQLCipher-backed SQLite; no libpq | Memory and optional store logs; SQLCipher linked; no libpq |
| PostgreSQL | PostgreSQL through libpq; no SQLCipher | Memory and log storage plus optional PostgreSQL; libpq and SQLCipher linked because the server keeps the SQLCipher agent dependency |

XFTP file contents always reside on disk; PostgreSQL stores only XFTP
metadata. SMP and Chat PostgreSQL schemas require the `pgcrypto`
extension from `postgresql-contrib`; the pinned XFTP metadata schema does
not call `pgcrypto`. Changing the package variant or configuration cannot
convert existing Chat profiles, store logs or database data. Use the
documented PostgreSQL import/export procedures for a new database or
keep the original backend data.

Service migrations are forward-only by default: the supplied rc.d
scripts pass `start --confirm-migrations up`, which applies forward
migrations and refuses downgrades for the XFTP metadata and SMP message
store; the pinned SMP queue store always applies queue-schema migrations
forward automatically. Back up configuration and data before upgrading. Migration `20261225_operator_reports` remains the latest SMP migration
and changes SMP report tables and converts existing report rows; the
current snapshot adds no new SQL migration. Downgrade reconstructs legacy
rows with new identifiers, and new SMP store-log report records are not
readable by older binaries. XFTP metadata import creates an absent
schema and refuses a schema containing file metadata; export refuses to
overwrite a log, and neither operation moves file contents. Restoring an
older version requires restoring matching package, configuration,
databases, logs and file stores together, which loses later writes.
Never force an incompatible ABI.

## Experimental XFTP split worker

Setting `SIMPLEX_PRIVSEP=1` enables the experimental split file-store
worker for `xftp-server start`. The default `xftp_server` service does
not set it, so unset, empty or `0` selects direct storage. Other values
reject startup. In split mode the network parent and file worker share
the `_simplexxftp` UID; this is a pathname, descriptor and promise
boundary, not a separate Unix identity.

The store root must be absolute, canonical, owned by the service user,
have no group, other or set-ID bits (0700 recommended), reject symlink
traversal and be separate from every other unveiled path. The parent
never unveils the store root, adds `unix` and `recvfd`; the worker has
`unix` and `sendfd` without Internet or DNS. Once selected, a missing or
failed worker is a hard error and direct access is never used as a
fallback. A worker failure stops file operations until service restart.

The mode is experimental, opt-in and not production-ready. Native
validation of worker death, malformed frames, ownership, shutdown and
both backends on the current commit remains required; arm64 validation
is pending. See the
[privilege matrix](../security/privilege-matrix.md) and
[service privileges](../architecture/privilege-separation.md).

## arm64 status

No native arm64 runner, native provenance path or accepted arm64 package
exists. The optional hosted `architectures=both` jobs build, sign and
test arm64 artifacts under QEMU CPU emulation on x86_64 after amd64
validation, but their reports are marked emulated and publication is
rejected. Physical arm64 behavior, performance, resource limits and
toolchain behavior remain unverified. Native arm64 publication requires
non-emulated validation on an authorized OpenBSD arm64 host and reviewed
workflow provenance support that is not yet implemented.

## Signature and reproducibility limits

The embedded signify signature authenticates a native package only when
verified against a pinned public key whose fingerprint was obtained
through a trusted channel. Installing that key under `/etc/signify`
trusts packages it signs system-wide. Aggregate SHA-256 and SHA-512
manifests, runtime/source tarballs and reports are outside the embedded
package signature; verify them separately. The historical `2026-12-27`
packages are unsigned.

Source pins, digests, resolved plans, linkage reports and SBOMs document
which inputs were selected, but they do not prove compiler correctness,
absence of vulnerabilities or full license compliance. Bit-for-bit
binary reproducibility has not been established. Independent rebuild
comparison is still valuable for investigating differences. See
[release evidence](release-evidence.md),
[release process](release-process.md) and
[supply-chain review](../security/supply-chain.md).
