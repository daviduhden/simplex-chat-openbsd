# OpenBSD patches and SimpleX compatibility cleanup

Every patch is stored as a unified diff with normalized relative paths,
deterministic application order, and exact zero-fuzz/zero-offset replay.
`scripts/prepare-toolchain.pl` applies `patches/<component>/common`, then the
architecture directory, then the channel directory. Both this script and
`scripts/prepare-sources.pl` run `patch -F 0` in the C locale and use
`scripts/PatchResult.pm` to check the process status and diagnostics.
A failed, ignored, reversed, shifted or fuzzy hunk stops preparation.
Words such as `offset` in echoed patch headers are not diagnostics.
The offline cases in `tests/run-tests.pl` cover this distinction. Native
replay still checks the actual patches against fresh source trees.

## Toolchain patch tracking

The GHC patch series was adapted from the OpenBSD ports `lang/ghc` 9.10.3
port (stable snapshot `408cc6acbb2871d2adc2f06b0efa10211d8ae4e1` and current
snapshot `610f16c2bd27f8e6aa95e42f9dcbb6986393eafb`) for GHC 9.14.2.

| Patch | Source | Status | Purpose |
| --- | --- | --- | --- |
| `patches/ghc/common/patch-compiler_GHC_Unit_State_hs` | OpenBSD `lang/ghc` | Adapted | Try `$topdir/include` first for `DerivedConstants.h` (GHC issue 20287); context adjusted for the 9.14.2 `initUnits` signature. |
| `patches/ghc/common/patch-hadrian_bootstrap_bootstrap_py` | OpenBSD `lang/ghc` | Retained, regenerated | Skip the brittle `ghc-pkg describe` builtin check caused by OpenBSD's `ghc-internal` package registration. |
| `patches/ghc/common/patch-hadrian_hadrian_cabal` | OpenBSD `lang/ghc` | Retained, regenerated | Remove `-qg` from Hadrian RTS options; offset regenerated to zero. |
| `patches/ghc/common/patch-libraries_ghc-boot_GHC_BaseDir_hs` | OpenBSD `lang/ghc` | Adapted | Use `Base.executablePath` when available and fall back to `getExecutablePath` for the bootstrap compiler. |
| `patches/ghc/common/patch-libraries_ghc-internal_src_GHC_Internal_System_Environment_ExecutablePath_hsc` | OpenBSD `lang/ghc` | Adapted | Implement OpenBSD `executablePath` using `getexecpath(3)`; retargeted to the GHC 9.14.2 source layout. |
| `patches/ghc/common/patch-testsuite_driver_testlib_py` | OpenBSD `lang/ghc` | Retained, regenerated | Strip OpenBSD linker warnings during output comparison and make `diff` treat files as text; zero-offset regenerated. |
| `patches/ghc/common/patch-testsuite_tests_codeGen_should_run_all_T` | OpenBSD `lang/ghc` | Retained | Raise `T3677` stack limit from 8k to 10k on OpenBSD. |
| `patches/ghc/common/patch-testsuite_tests_lib_base_executablePath_hs` | OpenBSD `lang/ghc` | Retained | Add OpenBSD to the `executablePath` tests, including query after deletion. |
| `patches/ghc/.../Strip.hs` | OpenBSD `lang/ghc` | Dropped | GHC 9.14.2 already contains OpenBSD `Strip.hs` handling; no patch is needed. |

Bound cabal-install patch series:

| Patch | Source | Purpose |
| --- | --- | --- |
| `patches/cabal-install/common/patch-bootstrap_bootstrap_py` | OpenBSD cabal bootstrap conventions | Use HTTPS Hackage URLs while keeping SHA-256 verification. |
| `patches/cabal-install/common/patch-cabal-install_cabal` | Base-bound adaptation | Allow `base-4.22.1.0` (`base >=4.13 && <4.23`). |
| `patches/cabal-install/common/patch-cabal-install-solver_cabal` | Base-bound adaptation | Allow `base-4.22.1.0` in the library and unit-test bounds. |

The GHC build keeps OpenBSD's linker/RTS port flags from `lang/ghc`:
`-Wl,--no-execute-only`, `-Wl,-z,nobtcfi`, `-Qunused-arguments`, and
`-fno-ret-protector` for RTS C objects. It does not request `-z wxneeded`,
`-fno-pie`, disabled TLS validation, or global warning suppression.

## SimpleX GHC 9.10 compatibility cleanup

SimpleX snapshots are pinned at Chat `0777fb0d` (with its upstream-declared
vendored SimpleXMQ `ab2e289d`) and standalone SimpleXMQ `63690e6c`.
`scripts/check-manifests.pl` permits the known `patch-simplexmq_cabal` offset
difference and the standalone `patch-cabal_project` extra file, and rejects
other divergence between both series.
Their upstream code targets GHC 9.14 (`data` namespace specifiers, `base-4.22`
bounds, and related syntax). The previous OpenBSD build used the GHC 9.10.3
package from ports and carried compatibility patches for GHC 9.10. With the
private GHC 9.14.2 toolchain those compatibility changes are obsolete and were
removed while retaining the functional, sandbox, networking, SQLCipher, and
PostgreSQL patches:

- Removed `PatternSynonyms` additions and `pattern` namespace substitutions
  from the Chat and MQ series, restoring upstream `data` namespace specifiers.
- Dropped the Chat `Messages.hs` `(:<>:)` CPP compatibility patch.
- Dropped the Chat `simplex-chat.cabal` boot-library bound relaxation patch.
- Removed the `simplexmq.cabal` GHC 9.10 boot-library bound relaxations while
  retaining the `-fno-builtin` libbbs build flag.
- Dropped the MQ/SimpleXMQ XFTP web test `toBS` compatibility patch and the
  GHC 9.10-only test conversion changes.

The resulting series contains:

- 16 Chat main patches (`patches/chat/main`), including the functional
  controller/terminal/cancellation fixes, schema snapshot update, and test
  timing/cleanup patches. The GHC 9.10 namespace-only patches were removed.
- 47 vendored SimpleXMQ patches (`patches/chat/simplexmq`), of which 46 are
  identical to the standalone MQ series; `patch-simplexmq_cabal` differs by a
  line offset because Chat's vendored SimpleXMQ pin is still `ab2e289d` while
  standalone MQ is `63690e6c`, and the standalone series has its own
  `patch-cabal_project`.
- 48 standalone MQ patches (`patches/mq/main`).

Both profiles also retain six dependency patch files across five groups
(`direct-sqlcipher`, `entropy`, `network`, `unix-time` with two files, and
`warp`). In total,
all 69 Chat patch files and 54 MQ patch files were replayed from fresh pinned
upstream extractions with zero fuzz and offsets for both SQLite and PostgreSQL
profiles, together with the 11 toolchain patches. The replayed patch trees are
static validation only; no native SimpleX compilation or runtime test was
performed in this step.

## Replaying statically

The repository's `scripts/prepare-toolchain.pl` and
`scripts/prepare-sources.pl` both take a fresh destination tree and a
SHA-256-addressed cache. Set `SOURCE_OFFLINE=1` to require all pinned files to
be cached, or omit it to download only verified pinned URLs. On OpenBSD, run
the same commands with base-system `tar`, `patch`, and `dos2unix` before
release. Any patch diagnostic with an offset or fuzz, or any residual reject
file, is a failure.
