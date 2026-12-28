# Distribution changes

Dates identify OpenBSD packages. See [all releases](https://github.com/daviduhden/simplex-chat-openbsd/releases)
for download links, checksums and the exact build environments.

## Unreleased

- The manual release workflow now requires signed packages and full
  amd64 validation on stable and current. Optional hosted arm64 QEMU
  jobs are diagnostic only and cannot publish. An amd64 release may
  publish while native arm64 infrastructure is pending.
- The test matrix adds upstream Chat, MQ and OpenBSD suites alongside
  signed installation, service, worker IPC and removal checks.
- Server patches validate paths before sandboxing and check descriptor
  setup failures in the IPC helper.
- Snapshots update SimpleX Chat to 3fd286b2 and SimpleXMQ to ad705f55,
  including report opt-in, webhook trust-store unveiling and migration
  `20261225_operator_reports`.

These changes still require native validation. The first release's
files and trust requirements remain unchanged.

## 2026-12-27

The [first distribution](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
shipped four unsigned amd64 packages for OpenBSD 8.0-stable and current.
Each channel offered SQLite/SQLCipher and PostgreSQL variants. Package
version `20261227` included SimpleX Chat 7.2.0.1 and SimpleXMQ 7.2.0.2.
See the [release evidence](docs/audit.md) and
[installation procedure](docs/packaging.md#unsigned-release-of-2026-12-27).
