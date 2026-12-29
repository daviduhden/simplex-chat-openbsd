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
- Snapshots update SimpleX Chat to
  `3fd286b2a678121af3bea70f883f9d1da6317560` and SimpleXMQ to
  `ad705f55510defbded8849c1293cf018285458fb`, including report opt-in,
  webhook trust-store unveiling and migration `20261225_operator_reports`.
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
