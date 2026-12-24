# OpenBSD static audit

Audit snapshot: December 23, 2026, working tree based on commit `26c6690`.
Static analysis and script tests are reported as such; the native baseline
workflow runs at `26c6690` were inspected through `gh` and are distinguished
from runtime functional validation that remains pending.

## Findings and decisions

| Severity | Finding | Status |
| --- | --- | --- |
| High | `build-cabal.sh` validated the complete toolchain before cabal-install existed, so a clean private-prefix build failed deterministically. | The bootstrap precheck now validates only GHC (and the prepared target marker); the full GHC/cabal check runs after installation. `tests/run-tests.pl` guards the ordering statically; the baseline private toolchain build at commit `26c6690` exercised the ordering natively on amd64. |
| High | Publication validation trusted manifests embedded in the artifact and did not validate linkage, license, man/rc.d, or Hackage bundle content. | `publish.pl` now compares static source-bundle inputs with the dispatched checkout, rejects extra static files, recomputes license inventory hashes, verifies Hackage `SHA256SUMS`, checks ldd backend invariants, and compares runtime/source man pages and `rc.d` files. |
| High | No automated static checks or script tests ran before expensive VM jobs. | Added `scripts/check-static.sh`, `scripts/check-manifests.pl`, and `tests/run-tests.pl`; both manual workflows run a read-only preflight/static job, and toolchain steps are shared through a local composite action. |
| High | SimpleX builds used OpenBSD's GHC 9.10.3 and cabal-install packages, while the pinned upstream snapshots target GHC 9.14 and needed GHC 9.10 compatibility patches. | The project now builds a private GHC 9.14.2 and cabal-install 3.16.1.0 toolchain from pinned sources with adapted OpenBSD patches and installs it only under `TOOLCHAIN_PREFIX`; the OpenBSD GHC 9.10.3 package is used only as bootstrap. `build.pl` rejects any `ghc` or `cabal` outside that prefix and records the toolchain versions and source digests. GHC 9.10-only namespace, `PatternSynonyms`, `(:<>:)`, and boot-bound patches were removed from the SimpleX series. Baseline manual amd64 workflow runs at commit `26c6690` built and validated the toolchain and compiled all four SimpleX variants; runtime functional and arm64 validation remain pending. |
| High | Toolchain source preparation could accept unpinned or missing bootstrap inputs or silently download during a build. | `sources/ghc.tsv`, `sources/cabal-install.tsv`, `sources/bootstrap.tsv`, and `sources/toolchain.tsv` pin every archive and Cabal revision; `prepare-toolchain.pl` verifies SHA-256 digests, archive members, symlinks, zero-fuzz/zero-offset patch replay, and that the bootstrap manifest exactly matches both pinned plans. `_build/tarballs` is prepopulated for offline bootstrap, `SOURCE_OFFLINE=1` requires a complete cache, and build jobs block bootstrap network access. |
| Medium | Hosted GitHub workflows can run only amd64 OpenBSD guests, while the target matrix includes arm64. | The manual workflow matrices cover stable/current amd64 only. Scripts check and support amd64 and arm64, and arm64 requires an operator-provided OpenBSD host; amd64 validation is never reported as arm64 validation. |
| High | The CI job ran Cabal and newly built binaries as root in the VM. | Guest provisioning keeps the privileges it needs. An unprivileged account builds the software and runs its version checks. |
| High | Source preparation could reuse an old tree. Downloads used a predictable partial filename, and local configuration could survive a previous run. | Preparation requires a fresh destination, verifies cached files against SHA-256, uses private copies, checks overlay destinations, and cleans up on failure. Cabal revisions are applied before patch replay. |
| High | The manuals described services that were missing, shared one service account, and included port 443 in the examples. | The distribution provides separate services and accounts, private configuration directories, umask 077, and examples with unprivileged ports. Service startup still needs native validation. |
| High | Certificate generation selected its executable through PATH. | The patches for both SimpleXMQ pins pass arguments directly and select the base-system `openssl` on OpenBSD. |
| High | The SMP and XFTP server `start` paths ran without pledge(2) or unveil(2). | The server start path now configures an allowlist of filesystem paths, rejects empty paths, paths containing NUL/CR/LF bytes, root path rules, invalid permissions, malformed PostgreSQL ports, and unsafe Unix socket hosts, locks the allowlist, and reduces the initial promise set by dropping `unveil`. The allowlist includes the resolver and time zone files read-only. The base remaining promises are `stdio rpath wpath cpath inet dns`; PostgreSQL database mode also requests `unix` and reveals only the exact configured Unix socket file and explicit TLS/password paths. `exec`, `error`, `proc`, and `prot_exec` are absent. Native OpenBSD validation is still required. |
| High | Chat was limited to SQLite/SQLCipher while upstream supports PostgreSQL as a compile-time exclusive backend, and the servers lacked optional PostgreSQL storage. | Builds now produce independent `sqlite` and `postgresql` variants with separate names, work directories, Cabal stores, plans, and metadata. Chat uses the upstream `client_postgres` flag; standalone servers use `server_postgres` and keep memory/store-log modes. Both backends are documented and statically validated; the baseline amd64 build compiled both variants, while native PostgreSQL migration and runtime tests remain pending. |
| High | PostgreSQL adds database credentials, remote TLS files, and AF_UNIX socket access to the sandboxed server `start` path. | The server parses URI and keyword connection strings plus selected libpq environment variables, rejects libpq service files, reveals only explicit TLS/password paths and the exact Unix socket file, and adds `unix` only when PostgreSQL storage is active. SMP activates that mode when either queue or message storage is `database`; XFTP activates it when file storage is `database`. The PostgreSQL data directory and socket directory itself are never revealed. Native connection, TLS, SCRAM, and sandbox validation is pending. |
| Medium | PostgreSQL deployment adds runtime and server-side dependencies and cryptographic differences from SQLCipher. | PostgreSQL artifacts select pinned `postgresql-libpq`, provider, and query packages with Cabal metadata revisions and require `postgresql-client` at runtime. The standalone server PostgreSQL build retains the upstream SQLCipher agent dependency, while the Chat PostgreSQL build excludes SQLCipher. Server deployment requires `postgresql-contrib` for `pgcrypto` and separate least-privilege roles. Documentation states that PostgreSQL does not provide SQLCipher encryption at rest. No credential, extension, backup, or restore test has run. |
| High | Local artifacts could appear one at a time. Remote publication verified checksums but skipped checks of archive contents, consistency across channels, and tag movement. | A completed local set becomes visible through one rename under a lock. Publication validates the complete member set, paths, types, modes, build metadata, Cabal plans, source manifests, and cross-channel consistency before checking the tag. |
| High | Publication ignored unexpected archive members, accepted unsafe member types, and did not reject escaping source symlinks. | Runtime archives are checked against an exact file allowlist and safe directory set. Source archives allow only known top-level entries, regular files, directories, and relative in-tree symlinks. Duplicate members, setuid/setgid/sticky or world-writable entries, hardlinks, devices, and path traversal are rejected. |
| Medium | Source extraction trusted archive paths, duplicate members, and symlinks. Unexpected files in patch directories were ignored. | Preparation lists archive members before extraction, rejects absolute paths, `..` components, duplicate members, and repeated separators, validates the extracted tree for escaping symlinks and special files, validates Cabal package paths, and rejects unexpected patch entries. |
| Medium | Build metadata did not record the exact upstream commit pins it was built from. | `build-info.txt` now records the Chat and MQ main commits and the vendored Chat SimpleXMQ commit. Publication checks those values against the source manifests and checks the source bundle copy against the runtime copy. |
| Medium | The publish job requested only `contents: write`, which removes unspecified token scopes. | The publish job now requests both `actions: read` for artifact download and `contents: write` for release creation. |
| Medium | The stable-channel check accepted the release kernel's version string and rejected kernels identified as 8.0-stable. | The build and guest checks accept both forms for 8.0. |
| Medium | The projects shared their Cabal configuration, cache, and store. Build metadata listed every package on the machine. | Each profile uses its own Cabal directories. The build metadata identifies the target system, relevant installed packages, and dynamic dependencies for each binary. |
| Medium | `allow-newer: *` allows resolutions outside upstream API and ABI expectations. | Both Chat and MQ profiles remove `allow-newer`; the GHC 9.10 boot-package bound relaxations in `simplex-chat.cabal` and `simplexmq.cabal` were removed with the private GHC 9.14.2 toolchain, so upstream constraints select the intended dependency set. Compare the resulting plans on each OpenBSD channel. |
| Medium | The existing network, TLS, HTTP/2, and SQLite patches contain functional changes beyond portability. | Both profiles follow the resolved upstream plans recorded per variant; the former aeson backport patch set, cryptostore, HTTP/2, and TLS 2.4 dependency patch sets were removed while the pinned `simplex-chat/aeson` fork remains for the current upstream pins. The shared source patches keep shutdown, cancellation, ownership, and portability fixes. Separating upstream fixes, compatibility changes, and local fixes still requires a baseline replay and functional tests. |
| Medium | The VM image, -current snapshot, package repository, and runner can change between runs. | Every workflow is manually triggered with `workflow_dispatch` only; no automatic push, pull request, schedule, or workflow-run triggers are present. Each artifact records its target and resolution. Exact reproduction requires pinning the image, toolchain, system packages, and transitive revisions for each variant. |
| Medium | SimpleX builds used Cabal's built-in HTTP-only transport over plain HTTP to Hackage and failed when mirror fallback selected HTTPS mirrors. | Build jobs install the OpenBSD `curl` package, `build.pl` requires it and writes an isolated Cabal configuration pinning `https://hackage.haskell.org/` with `http-transport: curl`, and publication metadata requires the `curl` package record. |
| Medium | License obligations for linked libraries depend on the resolved Cabal plan. | The source bundle includes the original archives and preserves their notices. The binary bundle includes the main project licenses, the repository BSD-3-Clause license, and a sorted SHA-256 inventory of license and notice files from the prepared source trees. A complete legal review of linked components remains pending. |
| Low | The service scripts left server diagnostics on the parent descriptor instead of the OpenBSD logger. | Both `rc.d` scripts set `daemon_logger="daemon.info"`. |
| Low | The guest helper assumed `RUNNER_TEMP` was defined. | The helper now fails with a clear message when it is missing. |
| High | The XFTP PostgreSQL sandbox import/helper were not guarded by `dbServerPostgres`, so SQLite-only builds referenced PostgreSQL options. | Both the standalone and vendored XFTP patch series now wrap the import and helper in `#if defined(dbServerPostgres)` and provide a no-op SQLite fallback. |
| High | PostgreSQL `port` values were interpolated into unveiled Unix socket paths without validation, allowing path traversal through malformed connection strings. | Sandbox parsing now requires decimal ports from 1 to 65535, absolute Unix socket hosts without control characters or `.`/`..` components, rejects service files, and limits unveil permissions to `r`, `w`, and `c`. |
| Medium | `pledge`/`unveil` FFI declarations were local and unconditional on non-OpenBSD platforms, and the sandbox did not reuse the typed binding library. | The shared CLI patch now uses the pinned `haskell-openbsd` typed `pledge`/`unveil`/`lockUnveil` bindings with the `openbsd80` flag behind `#if defined(openbsd_HOST_OS)` and fails closed on other platforms. Local path validation, PostgreSQL parsing, and `rwc`-only permission rules are retained. Native compilation remains pending. |
| High | The XFTP network process needed direct read/write access to the file store, so a compromise could reach all stored files even under pledge/unveil. | The experimental `SIMPLEX_PRIVSEP=1` mode starts a freshly executed pledged file worker before the parent sandbox, rejects file-store overlap with every other unveiled path, withholds the canonical store root from the parent's unveil list, and uses bounded socketpair IPC with `SCM_RIGHTS` descriptor passing and CLOEXEC. The worker unveils only the canonical root, opens files relative to a root directory descriptor with `O_NOFOLLOW`, removes entries with `unlinkat` relative to the opened parent directory, tracks/reaps the child, and omits `exec`/`error` from serving promises; the default service profile remains unchanged until native validation. |
| Medium | Publication checked libpq linkage only for Chat and did not enforce SQLCipher separation. | `build.pl` and `publish.pl` now check version reports and linkage for all three binaries: SQLite builds reject libpq, SQLite Chat and both server variants require SQLCipher, PostgreSQL servers require libpq and SQLCipher, and PostgreSQL Chat requires libpq and rejects SQLCipher. |
| Medium | `SIMPLEX_OFFLINE=1` did not propagate to source preparation and could not use prepopulated Cabal and source-archive caches. | `build.pl` now requires and copies `SIMPLEX_CABAL_CACHE`, validates and copies the required digest-addressed entries from `SIMPLEX_SOURCE_CACHE` (or repository `downloads/`), exports `SOURCE_OFFLINE=1`, records `source-date-epoch`, and documents the offline procedure; missing caches fail early. |
| Medium | Artifact provenance lacked a machine-readable dependency inventory and could accept unchecked source download caches. | Each variant now includes a deterministic CycloneDX 1.4 SBOM generated from manifests and resolved plans; `publish.pl` validates SBOM copies and the digest-addressed `downloads/` cache against manifests. |
| Medium | Several shell scripts removed locks/staging in signal traps without exiting, wrote metadata non-atomically, and allowed stale/world-writable archive or marker conditions. | Shell traps now exit on signals, metadata and packaging use temporary files and locks, validation markers bind a runtime digest, `restore-toolchain.sh` validates hardlink targets and directory modes, and verified extraction clears group-write and world-write bits while restore and publication reject world-writable entries. |
| Medium | Repository-authored scripts and documentation had no root license, and documentation contained stale patch counts, native-status claims, and an unsupported offline-build description. | Added root BSD-3-Clause `LICENSE`, synchronized source/runtime allowlists, corrected patch tables and counts (13 toolchain patches), and added architecture, release, native-validation, privilege-separation, and packaging guides. |
| Medium | Source preparation could modify pinned `.cabal` revision bytes during global line-ending normalization and did not scan residual patch files. | Normalization now runs per extracted archive before Cabal revisions are installed; residual `.rej`/`.orig` files fail preparation; static manifest checks cover package lists, project flags, PostgreSQL overlay separation, and exact patch-series divergence. |

## Source and patch review

The base manifests contain 24 Chat records and 16 MQ records. The Chat
`cabal.project` patch removed 12 Git pins: eleven are in `sources/chat.tsv`
and the `postgresql-simple` fork pin is in `sources/postgresql.tsv`. The MQ
patch removed 8: seven fork pins are in `sources/mq.tsv` and the
`postgresql-simple` fork pin is in `sources/postgresql.tsv`. The PostgreSQL
overlay `sources/postgresql.tsv` adds five records: four archives (three
from Hackage and the `postgresql-simple` fork) and one numbered Cabal
metadata revision (`postgresql-libpq` revision 2). The Chat manifest records
one numbered Cabal metadata revision and the MQ manifest one; the PostgreSQL
variants select the additional packages through separate
`.postgresql.packages` and `.postgresql.project` files. The static review
checked manifest structure, destinations, SHA-256 syntax, shared-pin equality,
and the visible pins. The combined SimpleX manifests contain 45 records: 42
archives and 3 Cabal revision files, with 28 distinct archive hashes, 30
distinct SHA-256 records overall, and 33 distinct destination+hash pairs.
Patch replay for the shared SimpleXMQ groups, the two new XFTP
privilege-separation patches, and the five shared `haskell-openbsd` patches
was checked against fresh extractions with zero fuzz and offsets; the full
native source preparation still requires the base-system `tar` and `patch` on
OpenBSD before release. Comparing submodule pins with upstream gitlinks still
requires access to the upstream Git trees. The action references in both
manual workflows are pinned to immutable commits.

The Chat main series contains 16 patches, the vendored SimpleXMQ series 49,
the standalone MQ series 50, and each profile has five shared
`haskell-openbsd` patches. Of the 49 vendored SimpleXMQ patches, 48 are
identical to the standalone series; `patch-simplexmq_cabal` differs by a line
offset because Chat pins its upstream-declared vendored SimpleXMQ snapshot
`ab2e289d` while standalone MQ is `63690e6c`, and standalone MQ adds
`patch-cabal_project`. Each profile also has six dependency patch files across
five groups (`direct-sqlcipher`, `entropy`, `network`, `unix-time` with two
files, and `warp`), giving 76 Chat patch files and 61 MQ patch files, plus 13
toolchain patches, for 150 patch files total; the four static configure
headers are installed verbatim. Native replay of the complete series with
the base-system tools remains pending. The diffs cover these areas.

- **Cryptography and FFI.** Both profiles follow the resolved upstream plans
  recorded in each artifact; the former Chat aeson backport patch set,
  cryptostore, HTTP/2, and TLS 2.4 dependency backports were removed. The
  pinned `simplex-chat/aeson` fork remains in `sources/chat.tsv` and
  `sources/mq.tsv` for the current pins. GHC 9.10 compatibility patches for `data` namespace
  specifiers, `PatternSynonyms`, and `(:<>:)` were removed now that the
  private toolchain supplies GHC 9.14.2.
  The shared transport patch aborts incomplete TLS contexts and falls back
  from TLS unique channel binding to tls-exporter; the transport client
  patch keeps TLS shutdown interruptible. Administrative operations use the
  LibreSSL utility from the base system. The original blst, libbbs, and
  secp256k1 sources still need review for ABI, failure paths, and instruction
  selection on amd64 and arm64. The SQLCipher backend installed by each
  channel also needs confirmation.
- **Networking and file descriptors.** `network` uses static headers.
  `unix-time` skips the configure step and declares the interfaces its C
  bridge expects. The transport diff prefers IPv4 when opening a single
  listening socket. Dual-stack behavior needs verification for each
  listener. Remote discovery explicitly joins individual IPv4 interfaces
  and ties the announcement source to the invitation. OpenBSD uses the
  kernel's keepalive timers with `SO_KEEPALIVE`.
- **Processes, threads, and SQLite.** The cancellation and shutdown
  patches wait for actions and finalizers, preserve asynchronous
  exceptions, and synchronize SQLite connections with transactions and
  savepoints. Signal handling, blocked finalizers, and restart after an
  interruption still need observation. `direct-sqlcipher` selects the
  system library and a SQLCipher-specific header directory.
- **Resource use.** Shared transport, client, agent, and store patches
  preserve cancellation and shutdown ownership, wait for workers and
  finalizers, and distinguish cancellation from ordinary disk errors. XFTP
  retains resumable downloads and receive deadlines. The former Chat
  HTTP/2 flow-control backport and TLS 2.4 shutdown tests were removed with
  those dependency patch sets; upstream HTTP/2 and TLS behavior needs
  native verification. Global limits and per-client peaks still need
  measurement, including SMP queues, connections, flow-control windows,
  concurrent transfers, and XFTP temporary files. Test full disks, log
  rotation, abrupt process termination during writes, and file descriptor
  exhaustion. Changes to protocol limits or retry behavior can affect
  legitimate clients.
- **PostgreSQL storage.** Chat selects the upstream `client_postgres` flag,
  which replaces the SQLite/SQLCipher dependencies with `postgresql-libpq`,
  `postgresql-simple`, and `raw-strings-qq`. The standalone servers select
  `server_postgres`, adding the same client libraries while leaving memory
  and store-log modes available at runtime; upstream's server PostgreSQL
  build still compiles the agent SQLite modules, so the SQLCipher packages
  remain selected for that variant. The build uses the OpenBSD
  `postgresql-client` package through libpq's pkg-config provider rather than
  a vendored library. `postgresql-libpq` revision 2, `postgresql-simple`
  from the `simplex-chat` fork at commit `b82b7742` (with raised GHC 9.14
  bounds), `postgresql-libpq-pkgconfig` 0.11, and `raw-strings-qq` 1.1 are
  pinned in `sources/postgresql.tsv`. The Chat
  and server PostgreSQL schemas come from upstream migrations; server schemas
  require the `pgcrypto` extension, and deployment, migration, and backup
  procedures are documented. No native build, database test, or migration was
  executed in this audit.
- **Sandboxing.** The server patches keep the policy in the existing CLI
  module and call the pinned `haskell-openbsd` package (commit
  `d081b2444b95a6536bc894b39dd61083e94bf340`, SHA-256
  `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`,
  BSD-3-Clause) for typed `pledge`/`unveil`/`lockUnveil` operations and the
  bounded `System.OpenBSD.Ipc` descriptor-passing module. The package is
  pinned in both source manifests and patched identically in both profiles.
  The CLI adds a PostgreSQL connection-string parser, exposes a variant of
  `sandboxServer` with controlled extra promises (`unix`, `sendfd`, `recvfd`),
  rejects empty paths, NUL bytes, root path rules, invalid permissions, and
  libpq service files. The standalone SMP and XFTP `start` paths build a path
  list from the validated INI file, reveal the resolver and time zone files
  read-only, configure `unveil(2)`, lock it, and then reduce the pledge set by
  dropping `unveil`. Database mode adds only the exact configured Unix socket
  file with `w` and explicit TLS/password file paths with `r` (or `rwc` for
  `sslkeylogfile`). The same CLI patch is kept in the vendored Chat SimpleXMQ
  tree for patch-series consistency, although the Chat build excludes the
  server modules. An opt-in experimental XFTP file worker (`SIMPLEX_PRIVSEP=1`)
  moves file-store access into a separately unveiled pledged process; the
  default profile and SMP `xftp-server` service behavior remain unchanged
  pending native validation.

## Sandboxing by phase

The implemented policy applies only to the server `start` command. The
administrative `init`, `cert`, `delete`, and database commands retain
their original filesystem and process privileges because initialization
and certificate renewal write keys and invoke the base-system `openssl`.
Run those commands with the restricted administrative environment
described in the service guide.

| Phase | Implemented operations and justification |
| --- | --- |
| Argument and configuration parsing | Runs before the sandbox. Parses command-line options, reads the INI file, validates paths, rejects empty paths, NUL bytes, root path rules, and invalid permissions, and resolves the allowlist (including canonical targets of existing symlinks). `init` and `cert` cannot run under the daemon policy because they execute `openssl` and create keys. |
| Promise setup | Calls `pledge(2)` with `stdio rpath wpath cpath inet dns unveil` (`unix` added as well only in the PostgreSQL server variant when database storage is enabled: SMP when either queue or message storage is `database`, XFTP when file storage is `database`) after the path list is computed, before credentials, listeners, stores, or web pages are opened. |
| Filesystem allowlist | SMP reveals the configuration directory for read, the state directory for read/write/create, `/dev/random` and `/dev/urandom` for read, the resolver and time zone files (`/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, and `/etc/localtime`) read-only, configured `[WEB] static_path` for read/write/create, custom `[WEB] cert` and `key` files for read, and, when `[NAMES]` is enabled, `/etc/ssl/cert.pem` and `SYSTEM_CERTIFICATE_PATH` if set. XFTP reveals its configuration and state directories, the configured `[FILES] path` for read/write/create, the same entropy devices and resolver/time zone files, and configured web static, certificate, and key paths. In PostgreSQL database mode, both servers additionally reveal only the configured Unix socket file derived from `db_connection` host/port with `w`, explicit libpq TLS files (`sslrootcert`, `sslcert`, `sslkey`, `sslcrl`, `sslcrldir`) and `passfile` with `r`, `sslkeylogfile` with `rwc`, and `/etc/ssl/cert.pem` plus `SSL_CERT_FILE`/`SSL_CERT_DIR` for `sslrootcert=system`. Service files are rejected; the PostgreSQL data directory is never revealed. Duplicate and covered paths are merged, and the list is locked with `unveil(NULL, NULL)`. |
| Promise reduction | Calls `pledge(2)` again with `stdio rpath wpath cpath inet dns`, plus `unix` only for PostgreSQL database mode, dropping `unveil` after the path list is locked. The final set is the minimum that preserves configuration and certificate reload, state and log updates, web static files, XFTP uploads and expirations, IPv4/IPv6 listeners, SMP proxy connections, the public-name resolver, outbound HTTPS requests, and, when selected, PostgreSQL Unix-socket database connections. |
| Initialization and serving | Runs under the final promise set and locked unveil list. `stdio` covers memory, timers, signals, and OpenBSD threads (`__tfork`), plus `/dev/null` access; `/etc/localtime` and the resolver files are explicitly unveiled read-only. `dns` covers name service lookups and outbound HTTPS resolution. `unix` covers AF_UNIX PostgreSQL sockets when database mode is enabled; libpq connects over TCP/IP using `inet`, resolves names using `dns`, and reads only revealed TLS and password files. `proc`, `exec`, `error`, `prot_exec`, `flock`, and `fattr` are not requested. |

In the experimental `SIMPLEX_PRIVSEP=1` XFTP worker mode, the parent starts
with the normal base promise set plus `unix sendfd recvfd unveil` and then
reduces to `stdio rpath wpath cpath inet dns unix sendfd recvfd` (plus
`unix` already requested for PostgreSQL); its unveil allowlist omits `[FILES]
path`. Before the parent sandbox, the native `spawnPledged` helper forks and
executes a fresh `xftp-server --privsep-file-worker FD ROOT` process with
`stdio rpath wpath cpath unix sendfd recvfd unveil prot_exec` exec promises
(the transient `prot_exec` covers dynamic-loader text mappings), closing all
other descriptors. The worker opens the canonical root directory before
locking `unveil` to that root with `rwc`, drops to `stdio rpath wpath
cpath unix sendfd recvfd` (dropping `unveil` and `prot_exec`), validates
relative requests, opens files with `O_NOFOLLOW` relative to the root
directory descriptor, and passes one file descriptor over a
12-byte-header bounded-64-KiB IPC frame. Neither serving process state
receives `exec` or `error`; the worker runs with the same UID as the parent and
the default path remains available until native tests are recorded.

Important native checks remain. Confirm that the GHC runtime and linked
libraries do not open an unlisted path or require an executable mapping
(which would need `prot_exec`) after the pledge call. Exercise normal
startup, certificate reload while serving, web static regeneration,
SMP proxy forwarding, `[NAMES]` resolution over HTTP and HTTPS, XFTP
upload/download/delete/expiry, control ports, log rotation, full disks,
signals, and shutdown. Check the `ps` pledge flag and `lastcomm` U/P
flags after each test. The XFTP file store path must remain stable across
restarts because the sandbox reveals only the configured path; old file
paths stored in the state log outside it would become inaccessible.
For PostgreSQL database mode, exercise local Unix-socket, TCP, and remote TLS
connections, SCRAM authentication, `pgcrypto` extension use, role/schema
permissions, migration confirmation and refusal of downgrades, import/export
commands, `db_store_log`, wrong credentials, unreachable hosts, and sandbox
rejection of service files and unconfigured paths. Verify that `unix` appears
only in database mode and that `ps`/`lastcomm` report no unexpected paths.

The Chat client is not sandboxed. It opens user-selected profile, export,
download, backup, web-preview, and file paths; uses terminal ioctls,
SQLCipher file locking or PostgreSQL libpq connections, proxies, transfers,
and remote control; and its module set includes optional process launching
for platform notifications. A static allowlist cannot cover those dynamic
choices without breaking legitimate use, so a native trace and separate
policy are needed before restricting Chat.

## First native validation

Baseline native runs at commit `26c6690` (December 20, 2026) completed
successfully on amd64 for the private toolchain build/fresh validation and for
all four SimpleX compile/package variants. The following checks remain
required for the current working tree and for arm64:

1. On OpenBSD, run `scripts/build-toolchain.sh`, `validate-toolchain.sh`, and
   `package-toolchain.sh` for each channel, then repeat validation from the
   extracted archive in a fresh guest. Recheck both SimpleX source digests and
   the three patch series with the base-system `tar`, `patch`, and `dos2unix`,
   compare upstream gitlinks and versions, and verify the pinned action commits
   and VM image provenance before running the workflow.
2. On amd64, record the kernel, private toolchain GHC 9.14.2 and
   cabal-install 3.16.1.0 versions, system package versions, and plans
   separately for 8.0-stable and -current and for both `sqlite` and
   `postgresql` variants. Repeat on arm64 with an operator-provided host.
   Inspect the ELF files and `ldd`
   output for all three binaries in both variants, check SQLCipher, libpq,
   and LibreSSL, and examine effective memory permissions. Keep the
   system's W^X policy in effect during these tests. Confirm that the
   PostgreSQL Chat variant does not link SQLCipher and that the SQLite
   variant does not link libpq; record whether the standalone server
   PostgreSQL binaries retain SQLCipher linkage.
3. Exercise all three binaries as unprivileged users. Initialize and
   renew certificates, start the services through `rcctl`, check IPv4
   and IPv6 listeners, send messages, transfer files, and try paths
   containing spaces. Verify permissions on keys, directories,
   databases, WAL files, and logs.
4. Install PostgreSQL from official packages with `postgresql-contrib`,
   initialize it with `scram-sha-256`, create least-privilege roles,
   databases, schemas, and `pgcrypto` extensions, and test local socket,
   TCP, and TLS connections. Exercise SMP and XFTP memory/store-log and
   database modes, first-run schema creation, forward migration and
   downgrade refusal, import/export commands, backups, restores, and
   rollback. Exercise the Chat PostgreSQL variant with `--create-schema`,
   custom schema prefixes, migrations, backup/restore, and concurrent
   access. Run these tests without using the `postgres` superuser for
   SimpleX roles and confirm the sandbox allows only configured socket and
   TLS/password paths.
5. Validate the server sandbox: start SMP and XFTP, inspect `ps` and
   `lastcomm`, test every configured feature and error path above, and
   run `cert` while a server is serving to exercise credential reload.
   Test custom `[WEB]` paths, `[NAMES]` over HTTPS, `filesPath` stability,
   PostgreSQL service-file rejection, and `unix` presence only in
   database mode. Treat any pledge violation, missing unveil path, or
   unexpected library fallback as a release blocker.
6. Test concurrent access, interruption and restart during transfers,
   quotas, slow clients, full disks, file descriptor exhaustion, TLS
   cancellation, and state recovery. Confirm that stopping SMP and XFTP
   frees sockets and other resources and that an upgrade preserves
   identity and data.
7. Verify both tarballs for both variants on clean systems, review
   `licenses.txt`, the main license texts, and the Cabal plan metadata,
   and run the manual workflow with publication disabled before
   considering a release. Perform a second build on each channel and
   variant and compare the plans, toolchain, tar metadata, and binaries.
   Bit-for-bit reproducibility remains unverified.
