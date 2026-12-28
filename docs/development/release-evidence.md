# Release evidence and audit limits

The record below identifies the code, packages and tests for a specific
publication. The [current validation procedure](testing.md) has changed
since that run. Use the historical record only for the exact tag under
review. The [release process](release-process.md) describes how to
publish and review future signed candidates. This page separates the
historical unsigned `2026-12-27` evidence from the procedure for a future
signed release.

## Reviewing a future signed candidate

Trace each claim to evidence from one workflow run and one full commit.
Do not reuse the unsigned historical run as evidence for a new build.

| Claim | Evidence to compare | Stop if |
| --- | --- | --- |
| Source identity | Dispatched SHA, checked-out commit, `SOURCES.tsv`, tagged manifests, build metadata, verified downloads and patch replay logs | Any source pin or tree differs without a reviewed patch or metadata revision |
| Binary identity | Per-program version and linkage reports, resolved plans, runtime file digests, package metadata and embedded signature | Linkage violates the [storage linkage matrix](compatibility.md#storage-backend-linkage), the key is untrusted or a payload differs |
| Native coverage | The four suites for each channel and backend on each published architecture, with `native.log`, `result.json` and `junit.xml` per invocation | A required result is missing, empty, skipped, pending, failed, canceled, inconsistent or emulated arm64 |
| Exact package tested | Lifecycle package name and SHA-256 in each architecture summary, signed package and release checksums | A digest refers to another package or to the unsigned candidate |
| Release identity | Annotated tag target, run head, publication date, draft downloads and public release asset list | A tag moved, a date changed, or a filename, byte count or digest differs |

The report validator in `.github/ci/report.py` compares discovery and
execution counts with the native log. JUnit represents one invocation.
Each published architecture needs 16 successful invocations, including a
lifecycle test per package. The [testing guide](testing.md) records the
explicit fixture exclusions and external integrations. Review those
separately because counts alone cannot identify omitted examples.

## 2026-12-27 historical record

### Unsigned publication

The [initial release](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
published four **unsigned amd64** packages at 06:51:12 UTC on December 27,
2026. Package version `20261227` came from the annotated tag object
`1551b6d7912202badee9c7ba23090cf1e1cdf1bc`. The tag target, the head of
[run 52044602617](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617)
and all four published `BUILDINFO` files identify the same distribution
commit, [efe94067e40debf989161cfb3c4fbee3caff1388](https://github.com/daviduhden/simplex-chat-openbsd/commit/efe94067e40debf989161cfb3c4fbee3caff1388).

| Input | Recorded revision |
| --- | --- |
| SimpleX Chat 7.2.0.1 | [92ed3662d6602166cb83943c86fb42907726d404](https://github.com/simplex-chat/simplex-chat/commit/92ed3662d6602166cb83943c86fb42907726d404) |
| SimpleXMQ 7.2.0.2, standalone and vendored | [2ae51aa7b2f4132ef66e59ea36080b53867cadf6](https://github.com/simplex-chat/simplexmq/commit/2ae51aa7b2f4132ef66e59ea36080b53867cadf6) |
| haskell-openbsd | [d081b2444b95a6536bc894b39dd61083e94bf340](https://github.com/daviduhden/haskell-openbsd/commit/d081b2444b95a6536bc894b39dd61083e94bf340) |
| Private toolchain | GHC 9.14.2 and cabal-install 3.16.1.0 |

The stable guests recorded OpenBSD 8.0 GENERIC.MP #27 and SQLCipher
4.19.0. The current guests recorded OpenBSD 8.0-current GENERIC.MP #214
and SQLCipher 4.21.0. Both PostgreSQL builds recorded postgresql-client
18.7. These are build environments. A later current snapshot may have
different library ABIs.

| Channel | Variant and successful job | SHA-256 of the native package |
| --- | --- | --- |
| 8.0-stable | [SQLite](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617/job/160975621701) | `3b47f6ae1eee0c9e24a1546868bd67aea3a6f1bb3b6b94e0c5ad32facb485bdb` |
| 8.0-stable | [PostgreSQL](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617/job/160975621669) | `1e2a46e5a18c7496211d2ca243af42ec938fdde4f1de5afb79f70ae9faaafa8c` |
| current | [SQLite](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617/job/160975621700) | `9f1afd74ff503b587ef023cf0bab1349958a6ce18488cd0cad582535e64b8d88` |
| current | [PostgreSQL](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617/job/160975621643) | `f96bd1c6b86d1d1f873fd418697754aa8371ec5025e3cd6604ccb6f165440b37` |

The audit downloaded all four packages again and computed both digests
from their bytes. Each matched the published
[SHA256](https://github.com/daviduhden/simplex-chat-openbsd/releases/download/2026-12-27/SHA256)
and [SHA512](https://github.com/daviduhden/simplex-chat-openbsd/releases/download/2026-12-27/SHA512)
manifests. The SHA-256 values also matched GitHub's release asset metadata.
These records share a source. Verify the historical files through a
trusted channel as described in the
[installation guide](../getting-started/installation.md). The
`2026-12-27` packages have no signify signature; a checksum downloaded
together with a package cannot establish authenticity.

### What the jobs exercised

The [tagged package harness](https://github.com/daviduhden/simplex-chat-openbsd/blob/2026-12-27/scripts/test-packages.sh)
and [Chat driver](https://github.com/daviduhden/simplex-chat-openbsd/blob/2026-12-27/scripts/test-chat.pl)
define the scope of these results.

- The jobs installed each package, queried installed files, checked
  versions and linkage, initialized private service directories and checked
  key ownership and modes.
- Local clients exchanged messages, uploaded a 256 KiB file, restarted
  both services, checked message history and downloaded the same bytes
  with the experimental XFTP worker. The clients then exchanged another
  message. The tests used routing domain 99.
- The SQLite checks rejected the plaintext SQLite header. The PostgreSQL
  jobs used a disposable socket-only cluster with peer authentication.
- The jobs checked service process counts, selected pledge promises and
  locked unveil status. After removal they checked retained configuration,
  fingerprints and the downloaded file.

The [publication job](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/52044602617/job/161005488296)
succeeded. This release provides no arm64 results, signed installation
evidence or complete upstream suite reports. It predates the exact
promise comparisons, separate IPC rejection probes and directory
validation changes described in the
[privilege matrix](../security/privilege-matrix.md).

## Limits of the evidence

- The optional hosted arm64 workflow uses QEMU emulation and is not
  publishable. Physical arm64 hardware behavior, performance and resource
  limits remain unverified pending an authorized non-emulated host.
- A locked unveil flag does not enumerate the allowed paths. Trace the
  configured feature set, including certificate reload, remote TLS,
  resolver paths and database credentials, on an isolated system.
- Successful fresh installs do not cover every prior schema, in-place
  upgrade, backup restore, interrupted migration or rollback.
- Compare independent builds before claiming byte-for-byte reproducibility.
  Package signatures and consistent plans cannot establish compiler
  correctness or the absence of vulnerabilities in native dependencies.
- The historical `2026-12-27` record is unsigned evidence for that tag
  only. Current main snapshots require new native validation and a signed
  release before any comparable claim.

Report suspected defects privately through the
[security policy](https://github.com/daviduhden/simplex-chat-openbsd/security/policy).
