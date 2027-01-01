# OpenBSD patches

Every patch is a unified diff with relative paths, a technical preamble,
an `Index:` header per touched file, deterministic application order, and
exact zero-fuzz, zero-offset replay. Patch groups live under `patches/`
for the private toolchain and both SimpleX profiles. Native replay and
tests remain necessary in addition to static checks.

## Exact replay mechanics

Both preparation scripts run with `LC_ALL=C` and apply each patch with
the base-system `patch` command:

```text
patch -f -F 0 -p0 -V none -d TARGET
```

The patch file is supplied on standard input, not with `-i`; standard
error is merged into captured standard output. `scripts/PatchResult.pm`
rejects any nonzero exit status, failed or ignored hunk, fuzz, offset,
or reversed/already-applied patch diagnostic. It inspects only
diagnostic lines, so words such as `offset` in echoed patch headers are
not treated as diagnostics. After replay, both scripts scan the whole
prepared tree and reject any residual `*.rej` or `*.orig` file.

Only regular, non-symlink `patch-*` files and the reviewed configure-header
files (`HsNetworkConfig.h`, `UnixTimeConfig.h`) are allowed in a patch group;
unexpected entries fail. Entries are sorted.

### Application order and group mapping

For toolchain components `ghc` and `cabal-install`,
`scripts/prepare-toolchain.pl` applies `patches/<component>/common`, then
the selected architecture directory (`amd64` or `arm64`), then the
selected channel directory (`stable` or `current`), skipping groups that
do not exist. Prepared toolchain trees are normalized to Unix line
endings before replay, except staged bootstrap inputs under
`_build/tarballs`, whose bytes must match the bootstrap plans. After
replay, the adapted `sources/cabal-install.openbsd.json` is installed as
`cabal-install/bootstrap/openbsd.json`, and both bootstrap plans are
checked against the exact Hackage archives and Cabal revisions in
`sources/bootstrap.tsv`, including local package versions.

For SimpleX profiles, `scripts/prepare-sources.pl` applies every sorted
directory under `patches/<profile>/`. Group names map to prepared tree
paths as follows:

| Profile | Group | Target directory in the prepared tree |
| --- | --- | --- |
| `chat` | `main` | `main` |
| `chat` | `simplexmq` | `simplexmq` |
| `chat` | `haskell-openbsd`, `direct-sqlcipher`, `entropy`, `network`, `unix-time` | Same name |
| `chat` | `warp` | `simplex-wai/warp` |
| `mq` | `main` | `main` |
| `mq` | `haskell-openbsd`, `direct-sqlcipher`, `entropy`, `network`, `unix-time` | Same name |
| `mq` | `warp` | `simplex-wai/warp` |

The `warp` group applies to the `simplex-wai` archive's nested `warp`
directory. The target directory must already exist. Extracted archive
files are normalized before pinned `.cabal` revisions are overlaid, so
the revision files stay byte-exact with their verified hashes. The
`base64-bytestring` fork has no local patch group; it is a
manifest-pinned local package listed in all four package lists.

### Headers, GitCommit and project generation

`HsNetworkConfig.h` and `UnixTimeConfig.h` in each profile's `network`
and `unix-time` groups are not patch diffs. After patch replay,
`scripts/prepare-sources.pl` installs them verbatim with mode 644:

| Source | Destination in the prepared tree |
| --- | --- |
| `patches/<profile>/network/HsNetworkConfig.h` | `network/include/HsNetworkConfig.h` |
| `patches/<profile>/unix-time/UnixTimeConfig.h` | `unix-time/cbits/config.h` |

The Template Haskell commit splice is a separate post-replay step so it
does not depend on an enclosing Git checkout. For `chat`,
`simplexmq/src/Simplex/Messaging/Server/Main/GitCommit.hs` receives the
40-hex commit from the `simplexmq` record in `sources/chat.tsv`; for
`mq`, `main/src/Simplex/Messaging/Server/Main/GitCommit.hs` receives the
commit from the `main` record in `sources/mq.tsv`. The script requires
exactly one `@SIMPLEXMQ_COMMIT@` placeholder and replaces it with that
commit. The application build later requires standalone server
`--version` output to contain the verified MQ `main` commit.

Finally, the script rejects an upstream `main/cabal.project` containing
remote `source-repository-package`, `repository` or `import` directives
and rejects an existing `cabal.project.local`. It generates
`main/cabal.project.local` from the selected package list (`packages:
../...` lines), then appends `sources/common.project` and the selected
`sources/<profile>[.postgresql].project`.

## Manifest and mirror invariants

`scripts/check-manifests.pl` runs without downloading or compiling and
checks the repository invariants that keep replay deterministic:

- Every source manifest has strict three-field records, safe relative
  destinations, allowed URL forms and no duplicate destinations. Chat and
  MQ manifests require `main` and `haskell-openbsd` records, and matching
  shared records between Chat and MQ. The PostgreSQL overlay cannot
  collide with base records.
- Toolchain metadata in `sources/toolchain.tsv` agrees with
  `sources/versions.tsv`, `sources/ghc.tsv` and
  `sources/cabal-install.tsv`, including the pinned bootstrap Ports
  commit.
- The cabal-install bootstrap plan agrees with its Hackage tarball and
  Cabal revision records and their URLs. Hadrian and cabal-install
  bootstrap entries form complete tarball and `.cabal` pairs.
- Base and PostgreSQL package lists keep PostgreSQL packages out of
  SQLite lists, include `openbsd` and `base64-bytestring` in all four,
  retain SQLCipher in standalone MQ's PostgreSQL list, and exclude it
  from Chat's PostgreSQL list.
  Projects disable `allow-newer` and remote directives, enable
  `+use-pkg-config` for PostgreSQL, and select the correct
  `client_postgres` or `server_postgres` flags.
- `sources/common.project` enables `+openbsd80` and pins a dated
  `index-state`. Both `patch-simplexmq_cabal` copies constrain
  `openbsd ==3.0.*`.
- `patches/chat/simplexmq` and `patches/mq/main` must be identical except
  for hunk line offsets in `patch-simplexmq_cabal`, which are allowed
  when upstream revisions shift, and the standalone-only
  `patch-cabal_project`. Unexpected extra files or content differences
  fail.
- `patches/chat/haskell-openbsd` and `patches/mq/haskell-openbsd` must
  have identical file names and byte-identical content. The two copies of
  `HsNetworkConfig.h` and `UnixTimeConfig.h` must also be byte-identical.
- Every `patch-*` and configure header has no CRLF line endings and no
  trailing whitespace on added lines. Each patch has a nonempty preamble
  before at least one `Index: path` header. The security policy version
  references must match `sources/versions.tsv`.

`check-manifests.pl` does not validate cross-profile MQ version pairing:
it does not require Chat's `simplexmq` commit/digest to equal standalone
MQ's `main` record, nor that Chat's upstream `cabal.project` names the
selected MQ revision. Those choices come from the reviewed manifests and
the shared output of `scripts/snapshot.pl --refresh`; see
[source manifests](source-manifests.md#intentional-latest-snapshot-pairing).

## Toolchain patch tracking

The GHC patch series was adapted from the OpenBSD Ports `lang/ghc` 9.10.3
port (stable snapshot `408cc6acbb2871d2adc2f06b0efa10211d8ae4e1` and
current snapshot `610f16c2bd27f8e6aa95e42f9dcbb6986393eafb`) for GHC
9.14.2.

| Patch | Source | Status | Purpose |
| --- | --- | --- | --- |
| `patches/ghc/common/patch-compiler_GHC_Unit_State_hs` | OpenBSD `lang/ghc` | Adapted | Try `$topdir/include` first for `DerivedConstants.h` (GHC issue 20287). Adjust context for the 9.14.2 `initUnits` signature. |
| `patches/ghc/common/patch-hadrian_bootstrap_bootstrap_py` | OpenBSD `lang/ghc` | Retained, regenerated | Skip the brittle `ghc-pkg describe` builtin check caused by OpenBSD's `ghc-internal` package registration. |
| `patches/ghc/common/patch-hadrian_hadrian_cabal` | OpenBSD `lang/ghc` | Retained, regenerated | Remove `-qg` from Hadrian RTS options. |
| `patches/ghc/common/patch-libraries_ghc-boot_GHC_BaseDir_hs` | OpenBSD `lang/ghc` | Adapted | Use `Base.executablePath` when available and fall back to `getExecutablePath` for the bootstrap compiler. |
| `patches/ghc/common/patch-libraries_ghc-internal_src_GHC_Internal_System_Environment_ExecutablePath_hsc` | OpenBSD `lang/ghc` | Adapted | Implement OpenBSD `executablePath` using `getexecpath(3)`. Retarget to the GHC 9.14.2 source layout. |
| `patches/ghc/common/patch-testsuite_driver_testlib_py` | OpenBSD `lang/ghc` | Retained, regenerated | Strip OpenBSD linker warnings during output comparison and make `diff` treat files as text. |
| `patches/ghc/common/patch-testsuite_tests_codeGen_should_run_all_T` | OpenBSD `lang/ghc` | Retained | Raise `T3677` stack limit from 8k to 10k on OpenBSD. |
| `patches/ghc/common/patch-testsuite_tests_lib_base_executablePath_hs` | OpenBSD `lang/ghc` | Retained | Add OpenBSD to the `executablePath` tests, including query after deletion. |

The GHC `Strip.hs` handling from older ports is already present in GHC
9.14.2 and needs no patch.

### cabal-install patches

| Patch | Source | Purpose |
| --- | --- | --- |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py` | OpenBSD bootstrap conventions | Use HTTPS Hackage URLs while keeping SHA-256 verification. |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py_ghc914` | Base/time-bound adaptation | Relax HTTP 4000.4.1 bounds for GHC 9.14.2 and assert both replacements occurred. |
| `patches/cabal-install/common/patch-cabal-install_cabal` | Base/semaphore-bound adaptation | Allow `base-4.22.1.0` and semaphore-compat 2.0 in cabal-install. |
| `patches/cabal-install/common/patch-cabal-install-solver_cabal` | Base-bound adaptation | Allow `base-4.22.1.0` in the library and unit-test bounds. |
| `patches/cabal-install/common/patch-semaphore_compat_v2` | API adaptation | Update job control and project building for the semaphore-compat 2.0 client/server API and serialized semaphore identifier. |

See [toolchain configuration](toolchain.md#build-and-validation-workflow)
for compiler, linker and runtime flags and [bootstrap](bootstrap.md) for
the scope of the built-in package check.

## SimpleX patch series

Chat and standalone MQ select the same latest MQ snapshot even though
Chat's upstream `cabal.project` names MQ
`26ca36fe8a8c80bcaccad5c917f17d112c5e683b`; the selected
`cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5` snapshot differs only by a CI
workflow PostgreSQL fsync change. The local Chat project patch removes
upstream Git source packages, including the MQ, updated `direct-sqlcipher`
and new `base64-bytestring` records, so both profiles build from verified
local packages. The common MQ patches in `patches/chat/simplexmq` and
`patches/mq/main` are identical. Only standalone MQ needs its own
`patch-cabal_project` because the vendored library uses Chat's project.
`scripts/check-manifests.pl` permits line-number differences in
`patch-simplexmq_cabal` when upstream revisions diverge.

- `patches/chat/main` covers the terminal, controller lifecycle,
  cancellation, event ordering, schema dumps and integration tests.
  Keep upstream GHC 9.14 namespace specifiers and boot-library bounds.
- The MQ series handles server confinement, XFTP file access, TLS,
  connection lifecycle, store behavior and integration tests. The
  `GitCommit.hs` template uses the verified MQ archive pin after replay.
- Both profiles pin `haskell-openbsd` at
  `d081b2444b95a6536bc894b39dd61083e94bf340` (archive SHA-256
  `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`).
  Keep the Cabal changes, Haskell IPC bindings, C helpers, header,
  umbrella exports and regression tests synchronized. The IPC patches
  add native tests for framing, descriptor passing, malformed frames,
  relative removal and spawn promises, plus whole-frame deadlines,
  per-chunk ancillary validation, signal shielding, error-pipe reporting,
  explicit environment snapshots and fd-3 normalization. The FFI needs
  the constructors of `CInt`, `CSize` and `CUInt` in scope.
- Dependency groups cover `direct-sqlcipher`, `entropy`, `network`,
  `unix-time` and `warp`. The last group targets `simplex-wai/warp`.
  The updated `direct-sqlcipher` fork adds
  `cbits/direct-sqlcipher.c`, which the OpenBSD `+systemlib` patch does
  not compile because it selects system SQLCipher. The
  `base64-bytestring` fork adds `encodeInto` and has no local patch
  group. Preparation installs `HsNetworkConfig.h` and
  `UnixTimeConfig.h` directly after applying the diffs. Review these
  headers separately when the target system or dependency version
  changes.
- The current snapshot's shared MQ patches adapt to `SizedBuilder`
  encoding (`smpEncode`/`strEncode` now produce builders;
  `smpEncodeBytes`/`strEncodeBytes` return bytes) and statement-cache
  connection records (`DBOpts.cacheStatements` and
  `DB.Connection.statements`). The SQLite store patches serialize
  close/reopen and recheck closed state under the connection lock,
  preserve closed-store transaction errors and closed-store statement
  cache inspection, use real savepoints for retry rollback, and retain
  migration backup handling with `copyFileWithMetadata`.
  `patch-simplexmq_cabal` keeps
  `-fno-builtin` alongside `-fwrapv` on the main `library` only; the new
  internal `ntruprime` library retains upstream `-fwrapv` and Linux
  `-O3`. There is no new SQL migration, schema file, wire protocol
  version or runtime INI option.

### OpenBSD sandbox hardening in the shared MQ patch

The shared `patch-src_Simplex_Messaging_Server_CLI_hs` implements these
checks.

- Uses the pinned `haskell-openbsd` typed `pledge`/`unveil`/`lockUnveil`
  bindings behind `#if defined(openbsd_HOST_OS)` and fails closed on other
  platforms.
- Restricts unveil permission letters to `r`, `w`, and `c` (no `x`).
- Rejects control characters in sandbox paths and NUL in permissions.
- Parses PostgreSQL connection strings/URIs and rejects service files.
- Validates every PostgreSQL port as decimal 1-65535 and requires Unix
  socket hosts to be absolute paths without control characters or
  `.`/`..` components before deriving `host/.s.PGSQL.<port>` rules.
- Permits only the `unix` and `recvfd` extra promises for the network
  servers: the split XFTP parent is granted both, while the worker
  separately requests `unix`/`sendfd`. There is no direct-storage
  fallback once split mode is selected.
- Rejects set-user-ID/set-group-ID execution, canonicalizes path rules
  and rejects writable paths that overlap read-only configuration, key,
  certificate or database paths.
- Installs exact configuration/credential file rules rather than
  unveiling the whole configuration directory.

`patch-src_Simplex_FileTransfer_Server_Main_hs` guards its PostgreSQL
sandbox import and helper with `#if defined(dbServerPostgres)` so
SQLite-only builds do not reference PostgreSQL-only options. The SMP main
patch guards its sandbox helper with the same condition. Its unconditional
`Store.Postgres.Options` import is a dependency-free module and does not
pull in PostgreSQL packages. The shared CLI patch and the XFTP and
notification server main patches default TLS certificate generation to
Ed25519 for LibreSSL. On OpenBSD they invoke base `/usr/bin/openssl`
(LibreSSL) and reject ED448 explicitly, while non-OpenBSD builds invoke
`openssl` from PATH. The XFTP main and app patches dispatch the private
`--privsep-file-worker` entry point before logging, start the worker only
when `SIMPLEX_PRIVSEP=1`, stop and reap it on shutdown, and withhold the
file store from the parent's unveil list in that experimental mode. SMP
and XFTP Server install SIGINT and SIGTERM handlers through
`System.Posix.Signals.installHandler` so `rcctl stop` and `restart` use
the orderly persistence path. The SMP Main patch selects the CA trust
store for the NAMES resolver and configured report webhook client
(nonempty `SSL_CERT_FILE`/`SSL_CERT_DIR`, else nonempty
`SYSTEM_CERTIFICATE_PATH`, else `/etc/ssl/cert.pem`). The rewritten MQ
`CLITests` patch keeps the new report opt-in and webhook tests in fresh
server processes with unprivileged ports and an external webhook
receiver.

### Native validation points

Exact replay checks source compatibility only. The following points
still require native validation on each target and backend:

- Lifecycle and shutdown changes, signal handling and orderly
  persistence, worker death and shutdown reaping, inherited descriptors,
  descriptor setup failures, malformed or late IPC frames, clean EOF
  handling, and the experimental split XFTP path with no direct fallback.
- SQLite statement-cache reuse, close/reopen serialization, savepoint and
  retry semantics, metadata-preserving migration backups, migration
  round trips, schema dumps, query-plan comparisons and system SQLCipher
  behavior.
- SMP/XFTP encoding equivalence across the builder conversions, with no
  wire protocol bump.
- TLS channel-binding fallback, LibreSSL Ed25519 certificate generation
  and ED448 rejection, PostgreSQL migration `20261225_operator_reports`
  (still the latest migration; the current snapshot adds no new SQL
  migration), downgrade behavior, SCRAM and TLS authentication.
- NAMES resolver and report webhook permissions, trust-store selection
  and exact revealed file and directory paths. Keep offline CA keys
  outside the revealed configuration directory unless a documented reload
  procedure requires them.
- Report opt-in behavior, existing configuration compatibility, control
  port toggles, store-log report parsing and backup retention, plus
  `smp-server init --yes` requiring `--accept-reports on|off`.
- Standalone `cabal.project.local`, generated `GitCommit.hs`, server
  `--version` output, missing/extra libraries from `ldd`, backend
  linkage and first-run package lifecycle on disposable guests.

Do not publish QEMU or emulated arm64 results. Native arm64 publication
requires non-emulated validation on an authorized host and native runner
and provenance support that the current workflow does not yet implement.

## Regenerate a patch

1. Use separate `mktemp -d` directories for each upstream checkout and
   its working copy. Verify the archive and any numbered Cabal metadata
   revision before editing. Match the preparation script's line-ending
   normalization and apply earlier patches in series order.
2. Compare the intent of the old patch with the new source. Remove it if
   upstream already implements the fix. For a required change, edit only
   the relevant lines and review adjacent CPP branches, string gaps,
   imports, tests and Cabal flags.
3. Produce a unified `diff -u -p` with paths relative to the patch
   target. Add a concise technical preamble, an `Index: path` line per
   file and headers `--- path.orig` and `+++ path`. For a new file use
   `/dev/null` as the original. Keep comments near 72 columns.
4. Mirror shared changes in both profiles. Run
   `perl scripts/check-manifests.pl` and the
   [static checks and clean replay](overview.md#check-inputs-without-compiling)
   with fresh destinations. An ignored or reversed hunk, fuzz, an offset,
   or a residual backup or reject file requires investigation.
5. Check the generated `cabal.project.local`, installed headers and
   generated `GitCommit.hs`. Native builds and tests remain necessary even
   after an exact replay; follow the [testing guide](../development/testing.md)
   and [release process](../development/release-process.md).

The original SimpleX patches and manuals drew on the
[OpenBSD Ports work in progress](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e59aed152b6cae61aedb6404b6bd67dc2bf).
This repository carries its own inputs and applies them independently.
Review the root BSD-3-Clause license and each upstream notice before
redistributing modified sources.
