# Threat model

This page records the assets, trust boundaries, threats, controls and
remaining exposure for maintainers reviewing a change or responding to
an incident. Operators should begin with
[package installation](../getting-started/installation.md) and
[service administration](../administration/services.md). See the
[security overview](overview.md),
[supply-chain guide](supply-chain.md),
[sandboxing guide](sandboxing.md) and
[privilege matrix](privilege-matrix.md) for related detail.

## Trust boundaries and threats

| Threat | Boundary at risk | Control to inspect | Remaining exposure |
| --- | --- | --- | --- |
| A moving branch or substituted archive changes a build | Source pins, manifests and patch replay | Compare both full upstream commits, the separate vendored MQ pin, archive hashes and Cabal revisions. Require fresh extraction and exact patch replay. Review the OpenBSD binding pin separately. | A digest authenticates bytes against the chosen manifest. Review changes to the manifest and source together; the reviewed commit remains trusted. |
| A dependency runs code during compilation | Build environment and private toolchain | Build as `simplexbuild` with a private toolchain in a disposable guest. Separate compiler, product, suite and installation jobs from the signer. Check pinned actions, patches and dependency revisions. | Setup scripts, Template Haskell, native code and guest images are trusted inputs. Guests are provisioned from official repositories with network access, and online builds run `cabal update` over HTTPS. |
| A malicious candidate reaches the signer | Candidate-to-signing handoff | Review the dispatched commit and candidate verification logic. Check package metadata and compare payload hashes against the runtime tree before signing. The signing job runs on a separate runner with read-only repository access and the `package-signing` environment. | A compromised builder could change binaries and matching reports together. Independent rebuild comparison remains valuable. A forced runner termination can bypass temporary key cleanup. |
| Someone substitutes a key, package or release asset | Distribution and operator verification | Authenticate the public key independently, verify the embedded package signature and compare digests with trusted manifests. Check the tagged commit and release URL. Only the publish job requests write access, and publication verifies a draft before release. | Installing the key grants system-wide package trust. A valid signature alone cannot establish release status, freshness or compatibility. Checksum manifests are outside the package signature and must be obtained through a trusted channel. |
| A network peer compromises a service | Service process, filesystem and network authority | Separate SMP and XFTP accounts, lock path rules, reject writable overlap and reduce promises before serving. Keep offline CA keys outside the host. Use the optional experimental XFTP split worker to withhold the file store from the network process, with no direct-access fallback. | Each process can still use its allowed files, descriptors and network operations. The split parent and worker share a UID; a compromised parent can request permitted store operations and use returned descriptors. Chat and administrative commands run with caller privileges. |
| A transfer exhausts disk, descriptors or memory | Host resources and service availability | Configure quotas and login class limits. Monitor capacity, open files, queues, logs and incomplete transfers. Exercise recovery in an isolated guest. | Process confinement does not reserve resources. Leave capacity for database recovery, migrations and log rotation. |

Back up identities, configuration and state separately. The
PostgreSQL variant requires its own access, transport and at-rest
protection policies. Use a dedicated XFTP filesystem where practical so
a full disk does not affect other state.

## Experimental XFTP split qualification

The `SIMPLEX_PRIVSEP=1` worker is opt-in and experimental. It shares the
`_simplexxftp` UID, so it is a pathname, descriptor and promise boundary
rather than a Unix identity boundary. The parent never unveils the store
root, receives at most one regular-file descriptor per open and streams
file bytes directly; file contents never cross the IPC channel. Once
split mode is selected, a missing or failed worker is a hard error and
there is no direct-storage fallback. Startup rejects invalid option
values, unsafe store ownership or mode, symlinked roots and overlap with
other unveiled paths. The parent reaps the worker on orderly shutdown;
transport failure marks the worker unavailable until service restart.

The path is implemented and native tests are present, but it is not
production-ready until the full current-commit native matrix passes on
amd64. The historical 2026-12-27 split check predates the current exact
promise comparisons, separate IPC rejection probes and directory
validation changes. Pending checks include worker death and recovery,
quota, expiry, concurrent same-sender uploads, malformed or late frames,
descriptor leaks, both storage backends and `+RTS -N2` behavior. QEMU
arm64 results are diagnostic only; arm64 validation remains pending
non-emulated evidence. See the
[testing guide](../development/testing.md) and
[privilege matrix](privilege-matrix.md).

## CA key rationale

Serving start paths unveil exact files: the server INI, `ca.crt`,
`server.crt`, `server.key`, `fingerprint`, optional web credentials and
configured state, runtime and database paths. The configuration
directory itself is never unveiled and `ca.key` is not in the serving
path list, so a compromised serving process cannot read the CA private
key directly.

The CA key must still be stored offline because the administrative
certificate command runs outside the serving sandbox with caller
privileges and invokes `/usr/bin/openssl` against the configuration
directory, including `ca.key` when a renewal needs the CA. Backups that
read the configuration directory can also read every file left there.
The CA private key can sign a replacement server certificate while
retaining the server identity. Restore it only temporarily for `cert`
under the service account with `umask 077` and mode `0600`, then move it
offline again. See [service certificates](../administration/services.md).

## Limits of evidence and manual checks

- **Executable layout and ASLR.** Position-independent code, PIE
  executables, writable executable segments, W^X exceptions and runtime
  address space randomization are not validated by the automated suite.
  Inspect installed executables, shared objects and the running system
  separately, and record manual evidence. Keep system protections
  enabled during diagnosis. The [toolchain guide](../building/toolchain.md)
  documents the linker flags used for GHC and RTS objects.
- **LibreSSL and TLS.** Certificate generation uses the base
  `/usr/bin/openssl` (LibreSSL) with Ed25519 default; confirm certificate
  behavior separately from the TLS libraries linked into each executable
  and from remote TLS, SCRAM or certificate override scenarios. The
  automated suite does not establish all of these combinations.
- **Path visibility.** A locked unveil process flag does not enumerate
  the allowed paths. Trace the configured feature set, including
  certificate renewal, remote TLS, resolver paths and database
  credentials, with `ktrace(1)` or equivalent and positive/negative path
  probes on an isolated OpenBSD guest.
- **Fresh installs and upgrades.** Successful fresh installs do not
  cover every prior schema, in-place upgrade, backup restore, interrupted
  migration or rollback. Test disposable schema copies separately.
- **Historical evidence.** The 2026-12-27 release was unsigned and
  covered four amd64 packages; it predates the current promise, IPC and
  directory changes and the expanded upstream suites. It is not evidence
  for the current commit. See the
  [release evidence](../development/release-evidence.md).
- **Reproducibility and signatures.** Package signatures, source pins,
  plans and CycloneDX inventories do not prove compiler correctness,
  absence of vulnerabilities, license compliance or byte-for-byte
  reproducibility. Compare independent rebuilds before making that
  claim.
- **Arm64.** Hosted arm64 jobs use QEMU CPU emulation and are diagnostic
  only. Physical arm64 behavior, performance and resource limits remain
  unverified pending an authorized non-emulated host and reviewed
  workflow provenance. The current workflow rejects publication with
  `architectures=both`.
