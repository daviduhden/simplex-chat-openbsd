# Maintaining the OpenBSD patches

Every patch is stored as a unified diff with relative paths, a technical
preamble, an `Index:` header per touched file, deterministic application order,
and exact zero-fuzz/zero-offset replay. `scripts/prepare-toolchain.pl` applies
`patches/<component>/common`, then the architecture directory, then the channel
directory. `scripts/prepare-sources.pl` applies profile patch groups in sorted
order. Both run `patch -F 0` in the C locale, use `scripts/PatchResult.pm` to
reject failures, ignored/reversed hunks, fuzz, and offsets, and reject residual
`.rej`/`.orig` files. Words such as `offset` in echoed patch headers are not
diagnostics. Native replay remains necessary in addition to static checks.

## Toolchain patch tracking

The GHC patch series was adapted from the OpenBSD Ports `lang/ghc` 9.10.3 port
(stable snapshot `408cc6acbb2871d2adc2f06b0efa10211d8ae4e1` and current
snapshot `610f16c2bd27f8e6aa95e42f9dcbb6986393eafb`) for GHC 9.14.2.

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

The GHC `Strip.hs` handling from older ports is already present in GHC 9.14.2
and needs no patch.

### cabal-install patches

| Patch | Source | Purpose |
| --- | --- | --- |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py` | OpenBSD bootstrap conventions | Use HTTPS Hackage URLs while keeping SHA-256 verification. |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py_ghc914` | Base/time-bound adaptation | Relax HTTP 4000.4.1 bounds for GHC 9.14.2 and assert both replacements occurred. |
| `patches/cabal-install/common/patch-cabal-install_cabal` | Base/semaphore-bound adaptation | Allow `base-4.22.1.0` and semaphore-compat 2.0 in cabal-install. |
| `patches/cabal-install/common/patch-cabal-install-solver_cabal` | Base-bound adaptation | Allow `base-4.22.1.0` in the library and unit-test bounds. |
| `patches/cabal-install/common/patch-semaphore_compat_v2` | API adaptation | Update job control and project building for the semaphore-compat 2.0 client/server API and serialized semaphore identifier. |

See [toolchain configuration](toolchain.md#build-and-validation-workflow)
for the compiler, linker and runtime flags and [bootstrap](bootstrap.md)
for the scope of the built-in package check.

## SimpleX patch series

[Chat](chat-update.md) and [MQ](mq-update.md) select the same latest MQ
master snapshot even though Chat's upstream `cabal.project` still names
an older MQ tag. The local Chat project patch removes upstream Git source
packages, so both profiles build from the verified vendored MQ archive.
The common MQ patches in `patches/chat/simplexmq` and `patches/mq/main`
are identical. Only standalone MQ needs its own `patch-cabal_project`
because the vendored library uses Chat's project. `scripts/check-manifests.pl`
permits line-number differences in `patch-simplexmq_cabal` when upstream
revisions diverge.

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
  Preparation installs `HsNetworkConfig.h` and `UnixTimeConfig.h`
  directly after applying the diffs. Review these headers separately
  when the target system or dependency version changes.

### OpenBSD sandbox hardening in the shared MQ patch

The shared `patch-src_Simplex_Messaging_Server_CLI_hs` implements these checks.

- Uses the pinned `haskell-openbsd` typed `pledge`/`unveil`/`lockUnveil`
  bindings behind `#if defined(openbsd_HOST_OS)` and fails closed on other
  platforms.
- Restricts unveil permission letters to `r`, `w`, and `c` (no `x`).
- Rejects control characters in sandbox paths and NUL in permissions.
- Parses PostgreSQL connection strings/URIs and rejects service files.
- Validates every PostgreSQL port as decimal 1-65535 and requires Unix socket
  hosts to be absolute paths without control characters or `.`/`..`
  components before deriving `host/.s.PGSQL.<port>` rules.
- Permits only the `unix` and `recvfd` extra promises for the network
  servers: the split XFTP parent is granted both, while the worker
  separately requests `unix`/`sendfd`. There is no direct-storage
  fallback once split mode is selected.
- Rejects set-user-ID/set-group-ID execution, canonicalizes path rules
  and rejects writable paths that overlap read-only configuration, key,
  certificate or database paths.
- Installs exact configuration/credential file rules rather than
  unveiling the whole configuration directory.

`patch-src_Simplex_FileTransfer_Server_Main_hs` guards its PostgreSQL sandbox
import and helper with `#if defined(dbServerPostgres)` so SQLite-only builds do
not reference PostgreSQL-only options. The SMP main patch guards its sandbox
helper with the same condition. Its unconditional `Store.Postgres.Options`
import is a dependency-free module and does not pull in PostgreSQL packages.
The shared CLI patch and the XFTP and notification server main patches default
TLS certificate generation to Ed25519 for LibreSSL. On OpenBSD they invoke base
`/usr/bin/openssl` (LibreSSL) and reject ED448 explicitly, while non-OpenBSD
builds invoke `openssl` from PATH. The XFTP main and app patches dispatch the
private `--privsep-file-worker` entry point before logging, start the worker
only when `SIMPLEX_PRIVSEP=1`, stop and reap it on shutdown, and withhold the
file store from the parent's unveil list in that experimental mode. SMP and
XFTP Server install SIGINT and SIGTERM handlers through
`System.Posix.Signals.installHandler` so `rcctl stop` and `restart` use the
orderly persistence path. The SMP Main patch selects the CA trust store
for the NAMES resolver and configured report webhook client (nonempty
`SSL_CERT_FILE`/`SSL_CERT_DIR`, else nonempty `SYSTEM_CERTIFICATE_PATH`,
else `/etc/ssl/cert.pem`). The rewritten MQ `CLITests` patch keeps the new
report opt-in and webhook tests in fresh server processes with unprivileged
ports and an external webhook receiver.

Review points still requiring native validation include lifecycle/shutdown
changes, worker death and shutdown reaping, malformed/late IPC frames,
SQLite savepoint/retry semantics, TLS channel-binding fallback, PostgreSQL
migration and SCRAM/TLS behavior, resolver permissions, and the exact revealed
file and directory paths. Keep offline CA keys outside the revealed
configuration directory unless a documented reload procedure requires them.

## Regenerate a patch

1. Use separate `mktemp -d` directories for each upstream checkout and
   its working copy. Verify the archive and any numbered Cabal metadata
   revision before editing. Match the preparation script's line-ending
   normalization and apply earlier patches in series order.
2. Compare the intent of the old patch with the new source. Remove it
   if upstream already implements the fix. For a required change,
   edit only the relevant lines and review adjacent CPP branches,
   string gaps, imports, tests and Cabal flags.
3. Produce a unified `diff -u -p` with paths relative to the patch
   target. Add a concise technical preamble, an `Index: path` line
   per file and headers `--- path.orig` and `+++ path`. For a new file
   use `/dev/null` as the original. Keep comments near 72 columns.
4. Mirror shared changes in both profiles. Run the [static checks and
   clean replay](building.md#check-the-inputs-without-compiling) with
   fresh destinations. An ignored or reversed hunk, fuzz, an offset,
   or a residual backup or reject file requires investigation.
5. Check the generated `cabal.project.local` and installed headers.
   Native builds and tests remain necessary even after an exact replay.

The original SimpleX patches and manuals drew on the
[OpenBSD Ports work in progress](https://github.com/daviduhden/wip-openbsd-ports/tree/12121e5).
This repository carries its own inputs and applies them independently.
Review the root BSD-3-Clause license and each upstream notice before
redistributing modified sources.
