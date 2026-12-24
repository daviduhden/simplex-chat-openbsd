# OpenBSD patches and SimpleX compatibility cleanup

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
| `patches/ghc/common/patch-compiler_GHC_Unit_State_hs` | OpenBSD `lang/ghc` | Adapted | Try `$topdir/include` first for `DerivedConstants.h` (GHC issue 20287); context adjusted for the 9.14.2 `initUnits` signature. |
| `patches/ghc/common/patch-hadrian_bootstrap_bootstrap_py` | OpenBSD `lang/ghc` | Retained, regenerated | Skip the brittle `ghc-pkg describe` builtin check caused by OpenBSD's `ghc-internal` package registration. |
| `patches/ghc/common/patch-hadrian_hadrian_cabal` | OpenBSD `lang/ghc` | Retained, regenerated | Remove `-qg` from Hadrian RTS options. |
| `patches/ghc/common/patch-libraries_ghc-boot_GHC_BaseDir_hs` | OpenBSD `lang/ghc` | Adapted | Use `Base.executablePath` when available and fall back to `getExecutablePath` for the bootstrap compiler. |
| `patches/ghc/common/patch-libraries_ghc-internal_src_GHC_Internal_System_Environment_ExecutablePath_hsc` | OpenBSD `lang/ghc` | Adapted | Implement OpenBSD `executablePath` using `getexecpath(3)`; retargeted to the GHC 9.14.2 source layout. |
| `patches/ghc/common/patch-testsuite_driver_testlib_py` | OpenBSD `lang/ghc` | Retained, regenerated | Strip OpenBSD linker warnings during output comparison and make `diff` treat files as text. |
| `patches/ghc/common/patch-testsuite_tests_codeGen_should_run_all_T` | OpenBSD `lang/ghc` | Retained | Raise `T3677` stack limit from 8k to 10k on OpenBSD. |
| `patches/ghc/common/patch-testsuite_tests_lib_base_executablePath_hs` | OpenBSD `lang/ghc` | Retained | Add OpenBSD to the `executablePath` tests, including query after deletion. |

The GHC `Strip.hs` handling from older ports is already present in GHC 9.14.2
and needs no patch.

Bound cabal-install patch series (five files):

| Patch | Source | Purpose |
| --- | --- | --- |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py` | OpenBSD bootstrap conventions | Use HTTPS Hackage URLs while keeping SHA-256 verification. |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py_ghc914` | Base/time-bound adaptation | Relax HTTP 4000.4.1 bounds for GHC 9.14.2 and assert both replacements occurred. |
| `patches/cabal-install/common/patch-cabal-install_cabal` | Base/semaphore-bound adaptation | Allow `base-4.22.1.0` and semaphore-compat 2.0 in cabal-install. |
| `patches/cabal-install/common/patch-cabal-install-solver_cabal` | Base-bound adaptation | Allow `base-4.22.1.0` in the library and unit-test bounds. |
| `patches/cabal-install/common/patch-semaphore_compat_v2` | API adaptation | Update job control and project building for the semaphore-compat 2.0 client/server API and serialized semaphore identifier. |

The GHC build keeps OpenBSD's linker/RTS port flags from `lang/ghc`:
`-Wl,--no-execute-only`, `-Wl,-z,nobtcfi`, `-Qunused-arguments`, and
`-fno-ret-protector` for RTS C objects. It does not request `-z wxneeded`,
`-fno-pie`, disabled TLS validation, or global warning suppression. The OpenBSD
`lang/ghc` port continues to use GHC 9.10.3 as its bootstrap package; this
repository keeps GHC 9.14.2 and cabal-install 3.16.1.0 as its reviewed
compatibility baseline. The baseline toolchain built and validated natively at
commit `26c6690`, and changes after that commit require the same manual
workflows before release.

## SimpleX patch series

SimpleX snapshots are pinned at Chat `0777fb0d` (with its upstream-declared
vendored SimpleXMQ `ab2e289d`) and standalone SimpleXMQ `63690e6c`.
`scripts/check-manifests.pl` verifies that the vendored and standalone MQ
series differ only in `patch-simplexmq_cabal` hunk line offsets, that the only
extra standalone file is `patch-cabal_project`, and rejects content drift or
unexpected files. Upstream code targets GHC 9.14 (`data` namespace specifiers,
`base-4.22` bounds, and related syntax). The previous GHC 9.10 compatibility
patches were removed with the private GHC 9.14.2 toolchain:

- Removed `PatternSynonyms` additions and `pattern` namespace substitutions
  from the Chat and MQ series, restoring upstream `data` namespace specifiers.
- Dropped the Chat `Messages.hs` `(:<>:)` CPP compatibility patch.
- Dropped the Chat `simplex-chat.cabal` boot-library bound relaxation patch.
- Removed `simplexmq.cabal` GHC 9.10 boot-library bound relaxations while
  retaining the `-fno-builtin` libbbs build flag.
- Dropped the MQ/SimpleXMQ XFTP web test `toBS` compatibility patch and the
  GHC 9.10-only test conversion changes.

The current series contains:

- 16 Chat main patches (`patches/chat/main`), including controller, terminal,
  cancellation, schema snapshot, and test timing/cleanup fixes.
- 49 vendored SimpleXMQ patches (`patches/chat/simplexmq`), of which 48 are
  identical to the standalone MQ series; `patch-simplexmq_cabal` differs by a
  hunk line offset because of the distinct pinned snapshot, and the standalone
  series has its own `patch-cabal_project`. The series now also carries the
  shared `patch-add_src_Simplex_FileTransfer_Server_Privsep_hs` and
  `patch-src_Simplex_FileTransfer_Server_hs` patches.
- 50 standalone MQ patches (`patches/mq/main`).
- Five shared `haskell-openbsd` patches in each profile
  (`patches/chat/haskell-openbsd` and `patches/mq/haskell-openbsd`):
  `patch-openbsd_cabal` (expose `System.OpenBSD.Ipc`/`cbits/ipc.c` and record
  GHC 9.14), `patch-add_cbits_ipc_c` (bounded framing, `SCM_RIGHTS`,
  `unlinkat` relative removal, and native `pledge`-constrained fork/exec),
  `patch-add_src_System_OpenBSD_Ipc_hs`,
  `patch-internal_initgroups_header` (`unistd.h`), and
  `patch-system_openbsd_hs` (umbrella re-export). These apply to the pinned
  `haskell-openbsd` commit
  `d081b2444b95a6536bc894b39dd61083e94bf340`.

Both profiles also retain six dependency patch files across five groups
(`direct-sqlcipher`, `entropy`, `network`, `unix-time` with two files, and
`warp`). In total there are 76 Chat patch files, 61 MQ patch files, and 13
toolchain patches: 150 patch files that must replay from fresh pinned
extractions with zero fuzz and offset on OpenBSD before release.

### OpenBSD sandbox hardening in the shared MQ patch

The shared `patch-src_Simplex_Messaging_Server_CLI_hs` now:

- uses the pinned `haskell-openbsd` typed `pledge`/`unveil`/`lockUnveil`
  bindings behind `#if defined(openbsd_HOST_OS)` and fails closed on other
  platforms;
- restricts unveil permission letters to `r`, `w`, and `c` (no `x`);
- rejects control characters in sandbox paths and NUL in permissions;
- parses PostgreSQL connection strings/URIs and rejects service files;
- validates every PostgreSQL port as decimal 1-65535 and requires Unix socket
  hosts to be absolute paths without control characters or `.`/`..`
  components before deriving `host/.s.PGSQL.<port>` rules;
- permits only the `unix`, `sendfd`, and `recvfd` extra promises, with
  `sendfd`/`recvfd` used by the experimental XFTP file worker.

`patch-src_Simplex_FileTransfer_Server_Main_hs` guards its PostgreSQL sandbox
import and helper with `#if defined(dbServerPostgres)` so SQLite-only builds do
not reference PostgreSQL-only options. The SMP main patch guards its sandbox
helper with the same condition; its unconditional `Store.Postgres.Options`
import is a dependency-free module and does not pull in PostgreSQL packages.
The shared CLI patch and the XFTP and notification server main patches default
TLS certificate generation to Ed25519 for LibreSSL; on OpenBSD they invoke base
`/usr/bin/openssl` (LibreSSL) and reject ED448 explicitly, while non-OpenBSD
builds invoke `openssl` from PATH. The XFTP main patch also intercepts the private
`--privsep-file-worker` entry point, starts the worker only when
`SIMPLEX_PRIVSEP=1`, and withholds the file store from the parent's unveil list
in that experimental mode.

Review points still requiring native validation include lifecycle/shutdown
changes, SQLite savepoint/retry semantics, TLS channel-binding fallback,
PostgreSQL migration and SCRAM/TLS behavior, plural resolver permissions, and
the breadth of the revealed configuration/state directories. Keep offline CA
keys outside the revealed configuration directory unless a documented reload
procedure requires them.

## Replaying statically

Both preparation scripts take a fresh destination tree and a SHA-256-addressed
cache. Set `SOURCE_OFFLINE=1` to require every pinned file to be cached, or
omit it to download verified pinned URLs. The cache is content-addressed:
`CACHE/<sha256>`. On OpenBSD, repeat the same commands with base-system `tar`,
`patch`, `dos2unix`, and `mandoc` before release. Any patch diagnostic with an
offset or fuzz, or any residual reject/backup file, is a failure. See
[reproducibility.md](reproducibility.md) and
[release.md](release.md) for the complete replay and release checklist.
