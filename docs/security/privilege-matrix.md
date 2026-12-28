# Privilege matrix

This is the canonical process and privilege matrix for the packaged
programs. Status labels are defined in the
[security overview](overview.md#status-vocabulary). The default SMP and
XFTP services run without privilege separation; the XFTP file-store
worker is experimental and opt-in. See [pledge policy](pledge.md),
[unveil policy](unveil.md), [sandboxing](sandboxing.md),
[IPC](../architecture/ipc.md) and
[privilege-separation architecture](../architecture/privilege-separation.md).

## Process and privilege matrix

| Executable or process | Parent / count | User / group | Responsibility | Initial promises | Final promises | Visible paths and permissions | IPC / resources | Validation status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `simplex-chat` | None / 1 | Caller account and groups | Interactive terminal client: profiles and agent stores, attachments, archives, exports, SOCKS/DNS and relay connections | None | None | Caller-visible filesystem; no server unveil policy | Terminal, network connections, caller-selected files and databases | `implemented`; outside server sandbox; lifecycle and native suites cover client flows; `current-commit-required` for the current snapshot |
| `smp-server` direct | None / 1 | `_simplexsmp:_simplexsmp` via `rc.d` | Listeners, protocol and connections, STM in-memory stores, store logs, optional PostgreSQL, web, NAMES, proxy and control | `stdio rpath wpath cpath inet dns unveil`; add `unix` for PostgreSQL Unix socket | `stdio rpath wpath cpath inet dns`; add `unix` for PostgreSQL Unix socket | Exact INI, `ca.crt`, `server.crt`, `server.key`, `fingerprint`, optional web cert/key, `/dev/random`, `/dev/urandom`, `/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, `/etc/localtime` read-only; `logPath` `rwc`; optional web static `rwc`; NAMES/webhook trust store read-only; PostgreSQL TLS/passfile read-only, Unix socket `w`, `sslkeylogfile` `rwc` | TCP listeners; store logs and STM; optional PostgreSQL, web, NAMES, proxy, control; no worker IPC | `implemented`; `static-only` invariants plus lifecycle `native-test-present`; historical 2026-12-27 predates exact current promise checks; `current-commit-required` on amd64; arm64 pending non-emulated evidence |
| `xftp-server` direct default | None / 1 | `_simplexxftp:_simplexxftp` via `rc.d` | Listeners, TLS, metadata, optional PostgreSQL, web pages, direct file-store access and streaming | `stdio rpath wpath cpath inet dns unveil`; add `unix` for PostgreSQL Unix socket | `stdio rpath wpath cpath inet dns`; add `unix` for PostgreSQL Unix socket | Exact INI, `ca.crt`, `server.crt`, `server.key`, `fingerprint`, optional web cert/key, runtime files read-only; `logPath` `rwc`; configured file-store root `rwc`; web static `rwc`; PostgreSQL paths | TCP listeners; metadata store logs; direct file store; optional PostgreSQL, web and control; no worker IPC | `implemented`; lifecycle `native-test-present`; historical 2026-12-27 predates current checks; `current-commit-required` on amd64; arm64 pending |
| `xftp-server` split parent `SIMPLEX_PRIVSEP=1` | None / 1 parent plus 1 worker child | `_simplexxftp:_simplexxftp`, shared with worker | Listeners, TLS, metadata, optional PostgreSQL, web and file streaming using descriptors returned by the worker | `stdio rpath wpath cpath inet dns unix recvfd unveil` | `stdio rpath wpath cpath inet dns unix recvfd` | Exact INI, certificates, fingerprint, optional web cert/key, runtime files read-only; `logPath` `rwc`; web static `rwc`; PostgreSQL paths; file-store root withheld; configuration directory and `ca.key` not unveiled | Private Unix socket pair to worker; receives at most one regular-file fd per open; never sends descriptors; serialized control lock; file bytes streamed on received fds outside lock; no direct fallback | `experimental`, opt-in and fail-closed; `implemented`; `static-only` checks plus split lifecycle `native-test-present`; `current-commit-required`; historical 2026-12-27 predates exact promise, IPC and directory changes; arm64 pending |
| `xftp-server --privsep-file-worker 3 ROOT` | Split parent / 1 worker child | `_simplexxftp:_simplexxftp`, shared UID not a separate identity | Opens, creates, checks and removes regular files under the canonical store root and returns descriptors | Exec ceiling via `spawnPledged`: `stdio rpath wpath cpath unix sendfd unveil prot_exec` | `stdio rpath wpath cpath unix sendfd` | Single unveil rule: canonical store root `rwc`; root opened with `O_DIRECTORY` and `O_NOFOLLOW`; regular files only, create mode `0600`; no Internet, DNS, configuration or CA paths; filtered environment `LC_ALL`, `LC_CTYPE`, `LANG`, `TZ`; standard streams kept | IPC fd 3 socket; transient close-on-exec error pipe fd 4 before `execve`; sends descriptors via `SCM_RIGHTS`; no `recvfd`; reaped on shutdown; one worker serialized for control operations | `experimental`; `implemented`; direct worker probe at `+RTS -N2` and IPC/spawn native tests present; `current-commit-required`; historical evidence predates current promise/IPC/directory hardening; arm64 pending non-emulated validation |
| Server admin commands (`init`, `cert`, `delete`, `database`) | None / one per invocation | Caller, or service account with `umask 077` for setup, renewal and database operations | Initializes configuration and state, generates or renews certificates using `/usr/bin/openssl`, deletes state or imports/exports database metadata | None; outside serving policy | None; outside serving policy | Caller or service-account filesystem; may access `cfgPath` including `ca.key` when restored for `cert`; base `/usr/bin/openssl` and normal environment | No service listeners or worker IPC; destructive deletion and forward migrations require operator care; PostgreSQL connections as configured | `implemented`; not sandboxed; lifecycle covers init and removal; `current-commit-required`; CA key rationale in [threat model](threat-model.md) |

## Shared rules and split requirements

The service identity names both user and primary group. Interactive and
administrative commands inherit the caller's groups. Service directories
should be mode `0700` and private keys mode `0600`; the supplied `rc.d`
scripts set `umask 077` and pass `start --confirm-migrations up`. Keep
the CA private key offline because the unconfined `cert` command and
configuration backups can read it; see
[service certificates](../administration/services.md).

Avoid the top-level `delete` command on packaged service paths. The
service account can erase its configuration files but cannot remove the
root-owned configuration directory under `/etc/simplex`, so deletion can
destroy credentials before removing state under `/var/simplex`. Follow
the [installation removal procedure](../getting-started/installation.md)
and review retained data separately.

Split mode requires `SIMPLEX_PRIVSEP=1`; unset, empty or `0` selects
direct storage and other values abort startup. The worker shares the
service UID, adds only a pathname, descriptor and promise boundary, uses
the installed `xftp-server` binary rather than an auxiliary executable,
and is reaped on orderly shutdown. Missing or failed workers are hard
errors with no direct-access fallback. Its store root must be canonical
and absolute, not `/`, without symlink traversal, owned by the service
user with no group, other or set-ID bits, separate from every other
unveiled path, and preferably mode `0700`. No confined role requests
forbidden promises; `prot_exec` is only the worker exec ceiling.

## Implementation map

| Source in the prepared tree | Responsibility |
| --- | --- |
| `Simplex.Messaging.Server.CLI` | Shared rule validation, overlap rejection, set-ID rejection, PostgreSQL parsing and typed pledge/unveil operations under `openbsd_HOST_OS` |
| `Simplex.Messaging.Server.Main` and `Simplex.FileTransfer.Server.Main` | Server-specific exact paths, startup order, path preparation, sandbox invocation, split worker start/stop and certificate algorithm defaults |
| `Simplex.Messaging.Server` and `Simplex.FileTransfer.Server` | Orderly `SIGINT`/`SIGTERM` shutdown, persistence of messages, notifications, metadata and statistics, and worker cleanup ordering |
| `Simplex.FileTransfer.Server.Privsep` | Store validation, spawn handshake, request/reply validation, worker lifecycle and no-fallback storage wrappers |
| `System.OpenBSD.Ipc` and `cbits/ipc.c` | Typed wrappers, native spawn, bounded message framing, descriptor passing and relative removal |

Both `sources/chat.tsv` and `sources/mq.tsv` pin
[haskell-openbsd](https://github.com/daviduhden/haskell-openbsd/tree/d081b2444b95a6536bc894b39dd61083e94bf340)
version 3.0.0 at commit `d081b2444b95a6536bc894b39dd61083e94bf340`,
archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
The shared Cabal project enables `+openbsd80` and pins Hackage
`index-state`. Both profiles apply identical `haskell-openbsd` patches,
including IPC tests, signal and descriptor hardening and native suite
coverage. See [OpenBSD integration](../architecture/openbsd-integration.md)
and [patch maintenance](../building/patches.md).

## Validation evidence and status

| Evidence | Coverage | Limit and status |
| --- | --- | --- |
| Historical 2026-12-27 release ([release evidence](../development/release-evidence.md)) | Four unsigned amd64 packages for stable and current with both backends; install, process count, selected promise and locked unveil checks, local message and 256 KiB file transfer including experimental split download, and removal | Predates exact promise comparisons, separate IPC rejection probes, directory validation changes and the expanded suites. It is not current-commit evidence, has no arm64 or signed-package lifecycle result and does not cover all upstream suites. |
| Static and repository checks (`scripts/check-static.sh`, `scripts/check-manifests.pl`, `tests/run-tests.pl`) | Mirrored patch groups, exact replay, forbidden promise omission, set-ID ordering, overlap rejection, exact configuration paths, PostgreSQL parsing, trust-store synchronization and IPC invariants | `static-only`; cannot prove syscall confinement or descriptor ownership. |
| Native tests present (`openbsd-tests`, `scripts/test-packages.sh`, `scripts/test-chat.pl`) | IPC framing and malformed frames, descriptor ownership, relative removal, spawn exec promises; installed package process count, UID, routing domain, `p/U` state, exact promise sets, worker protocol clean EOF and nonzero protocol failure, split upload/download and shutdown reaping, `+RTS -N2` split parent and direct worker, PostgreSQL rejection cases and store-root validation | `native-test-present`; results must come from a full workflow run on the exact current commit. `current-commit-required`; QEMU arm64 is diagnostic only and cannot publish. |
| Experimental XFTP split | Opt-in fail-closed worker with no direct fallback and shared UID | `experimental`; current-commit native validation remains required before treating it as production-ready. |

The per-process rows above summarize the [testing guide](../development/testing.md),
which lists the complete suite coverage, entry points, historical
exclusions and additional manual checks. The
[compatibility guide](../development/compatibility.md) describes current
release status and arm64 limits. Additional manual work still includes
native path tracing, worker death and recovery, quota and expiry,
concurrent uploads, resource limits, network and TLS combinations,
storage upgrades and backup restoration. Process flags alone cannot
enumerate unveiled paths.
