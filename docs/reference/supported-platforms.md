# Supported platforms

The supported matrix lists OpenBSD channel, architecture and storage
backend combinations, what was built or tested, and whether published
binaries exist. Status definitions and limits are explained in
[compatibility](../development/compatibility.md). Installation and
verification procedures are in the
[installation guide](../getting-started/installation.md) and
[requirements](../getting-started/requirements.md).

## Latest published release: 2026-12-27

The published evidence below belongs to the
[first release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
and its [native checks](../development/release-evidence.md). It does not
certify later code, later OpenBSD-current snapshots or the current
unreleased snapshot.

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

## Current main snapshot: unreleased and pending

Current `main` contains an unreleased snapshot for package version
`20261228` with SimpleX Chat `7.2.0.1`, SimpleXMQ `7.2.2.0`,
`haskell-openbsd` `3.0.0`, GHC `9.14.2` and cabal-install `3.16.1.0`.
It has not completed native validation and has no published packages or
release tag.

| OpenBSD | Architecture | Storage | Current main build status | Functional tests | Published binaries |
| --- | --- | --- | --- | --- | --- |
| 8.0-stable | amd64 | SQLite/SQLCipher | Pending native validation | Pending native validation | None |
| 8.0-stable | amd64 | PostgreSQL | Pending native validation | Pending native validation | None |
| current | amd64 | SQLite/SQLCipher | Pending native validation | Pending native validation | None |
| current | amd64 | PostgreSQL | Pending native validation | Pending native validation | None |
| 8.0-stable | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| 8.0-stable | arm64 | PostgreSQL | Unverified | Unverified | None |
| current | arm64 | SQLite/SQLCipher | Unverified | Unverified | None |
| current | arm64 | PostgreSQL | Unverified | Unverified | None |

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
