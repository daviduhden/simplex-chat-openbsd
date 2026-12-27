# Distribution changes

Dates identify OpenBSD packages. See [all releases](https://github.com/daviduhden/simplex-chat-openbsd/releases)
for download links, checksums and the exact build environments.

## Unreleased

- The manual release workflow now requires signed packages and separate
  validation of amd64 and emulated arm64 on stable and current.
- The test matrix adds upstream Chat, MQ and OpenBSD suites alongside
  signed installation, service, worker IPC and removal checks.
- Server patches validate paths before directory creation and check
  descriptor setup failures in the IPC helper.

These changes still require native validation. The first release's
files and trust requirements remain unchanged.

## 2026-12-27

The [first distribution](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
shipped four unsigned amd64 packages for OpenBSD 8.0-stable and current.
Each channel offered SQLite/SQLCipher and PostgreSQL variants. Package
version `20261227` included SimpleX Chat 7.2.0.1 and SimpleXMQ 7.2.0.2.
See the [release evidence](docs/audit.md) and
[installation procedure](docs/packaging.md#unsigned-release-of-2026-12-27).
