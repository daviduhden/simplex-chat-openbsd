# Supported platforms

The supported matrix lists OpenBSD channel, architecture and storage
backend combinations, what was built or tested, and whether published
binaries exist. Status definitions and limits are explained in
[compatibility](../development/compatibility.md). Installation and
verification procedures are in the
[installation guide](../getting-started/installation.md) and
[requirements](../getting-started/requirements.md).

## Historical unsigned release: 2026-12-27

The evidence below belongs to the
[first release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
and its [native checks](../development/release-evidence.md). It does not
certify later code, later OpenBSD-current snapshots or newer rolling
snapshots. For the latest signed release and its platform matrix, see
[Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest).

| OpenBSD | Architecture | Storage | Build verified | Functional tests | Published binaries |
| --- | --- | --- | --- | --- | --- |
| 8.0-stable | amd64 | SQLite/SQLCipher | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| 8.0-stable | amd64 | PostgreSQL | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| current | amd64 | SQLite/SQLCipher | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| current | amd64 | PostgreSQL | Yes, 2026-12-27 | Passed, 2026-12-27 | Unsigned 2026-12-27 package |
| 8.0-stable | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| 8.0-stable | arm64 | PostgreSQL | Unverified | Unverified | None |
| current | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| current | arm64 | PostgreSQL | Unverified | Unverified | None |

The four amd64 packages are unsigned and predate the current signing
path, expanded upstream suites, report validator and expanded
XFTP/PostgreSQL probes. Use the historical unsigned verification
procedure only for those files. There are no arm64 binaries, signed
installation results or complete upstream suite reports for this
release.

## Current frozen snapshot

Current `main` freezes package version `20270102` with SimpleX Chat
`7.2.0.1` at `e016808e7f5cab2f2856979b4e67a62f17122d26`, SimpleXMQ
`7.2.2.0` at `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`,
`haskell-openbsd` `3.0.0` at
`d081b2444b95a6536bc894b39dd61083e94bf340`, GHC `9.14.2` and
cabal-install `3.16.1.0`. This snapshot has not been published yet;
downloadable signed packages, native validation summaries and the
platform matrix for this snapshot are recorded in the dated release notes
and validation JSON at
[Releases](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)
once native validation completes. Static checks alone do not certify a
build or platform.

Hosted `architectures=both` runs apply QEMU arm64 emulation only as a
diagnostic after the complete amd64 gate. Emulated reports are not
publishable. Native arm64 validation and publication support remain
pending an authorized non-emulated host and workflow provenance path.

## Requirements summary

- OpenBSD 8.0-stable or a matching OpenBSD-current snapshot on amd64; arm64
  remains unverified with no published binaries. On current, compare the
  running kernel and shared libraries with the package `.BUILDINFO` and
  linkage reports; a newer snapshot can change the ABI.
- Package dependencies: `gmp`, `libffi`, `libiconv`, `sqlcipher` and
  `zstd` for both variants. PostgreSQL packages also require
  `postgresql-client`; a local PostgreSQL database requires
  `postgresql-server` and `postgresql-contrib`.
- Choose `sqlite` for local Chat profiles and memory/log relay storage,
  or `postgresql` for PostgreSQL Chat and optional PostgreSQL server
  storage. XFTP file contents always need a private disk store. The
  variants share installation paths and conflict; install one.
- The private build toolchain uses GHC 9.14.2 and cabal-install 3.16.1.0;
  packages require no compiler. No Ports tree is needed.
- Keep the experimental XFTP split worker disabled unless intentionally
  evaluating it with `SIMPLEX_PRIVSEP=1` and a validated private store.
  It is not production-ready.

See [compatibility](../development/compatibility.md) for status
meanings, backend linkage, migration and downgrade limits, arm64 status
and signature/reproducibility limits. See the
[installation guide](../getting-started/installation.md) for download,
verification and installation commands.
