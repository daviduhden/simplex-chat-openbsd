# Distribution changes

Dates identify OpenBSD packages. See [all releases](https://github.com/daviduhden/simplex-chat-openbsd/releases)
for download links, checksums and the exact build environments.

## Current rolling snapshot

- The manual release workflow requires signed packages and full amd64
  validation on stable and current for publication. Optional hosted
  arm64 QEMU jobs are diagnostic only; publication with `architectures=both`
  is rejected, and native arm64 publication awaits non-emulated runner
  and provenance support.
- The test matrix adds upstream Chat, MQ and OpenBSD suites alongside
  signed installation, service, worker IPC and removal checks.
- Server patches validate paths before sandboxing and check descriptor
  setup failures in the IPC helper.
- The current source manifest records package `20270102` with source
  epoch `1798734832`, updating SimpleX Chat to
  `e016808e7f5cab2f2856979b4e67a62f17122d26` and SimpleXMQ to
  `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`. SimpleXMQ switches to
  `SizedBuilder` encoding (`smpEncode`/`strEncode`, with
  `smpEncodeBytes`/`strEncodeBytes`), adds the internal `ntruprime`
  library, statement caching through `DBOpts.cacheStatements` and
  `DB.Connection.statements`, and metadata-preserving SQLite migration
  backups; Chat adapts to the builder API, statement cache, batched
  chat-list/current-member SQL and updated query plans. The snapshot
  retains report opt-in, webhook trust-store unveiling and migration
  `20261225_operator_reports`, and adds no new SQL migration, wire
  protocol version or runtime INI option.
- The source manifests update `direct-sqlcipher` to
  `4cd53db5ffebb43e2431afddd567bb73bf1b4135` and add the SimpleX
  `base64-bytestring` fork at
  `7d4eb383db1ff7876331e8cc568eee199717429f` providing `encodeInto` to
  both profiles and all package lists. The new
  `cbits/direct-sqlcipher.c` is not compiled in OpenBSD `+systemlib`
  builds. Chat's upstream `cabal.project` names MQ
  `26ca36fe8a8c80bcaccad5c917f17d112c5e683b`; pairing the latest MQ
  commit remains intentional because the only difference is a CI
  workflow PostgreSQL fsync change.
- Human documentation is reorganized by audience under `docs/`, with
  separate installation, administration, architecture, security,
  development and reference guides. Maintainer procedures remain
  separate from user documentation.

Native validation status is recorded in each dated release's validation
reports. The historical first release's files and trust requirements remain
unchanged.

## 2026-12-27

The [first distribution](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
shipped four unsigned amd64 packages for OpenBSD 8.0-stable and current.
Each channel offered SQLite/SQLCipher and PostgreSQL variants. Package
version `20261227` included SimpleX Chat 7.2.0.1 and SimpleXMQ 7.2.0.2.
See the [release evidence](docs/development/release-evidence.md) and
[installation procedure](docs/getting-started/installation.md#unsigned-release-of-2026-12-27).
