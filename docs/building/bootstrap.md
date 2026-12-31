# Bootstrapping the toolchain

Use the [toolchain guide](toolchain.md) for authorized build commands and
environment. This guide explains how the installed OpenBSD compiler
becomes a private GHC 9.14.2 and cabal-install 3.16.1.0 pair.

## OpenBSD bootstrap GHC

`scripts/bootstrap-toolchain.sh` runs `ghc --numeric-version` and
requires exactly `9.10.3`. It also requires `ghc-pkg` and rejects root
execution. The bundled
`hadrian/bootstrap/plan-bootstrap-9_10_3.json` selects that compiler.
Record the package build and its registered libraries on each target.
The scripts do not use GHCup or a downloaded binary bindist.

The OpenBSD port patch in
`patches/ghc/common/patch-hadrian_bootstrap_bootstrap_py` disables the
`ghc-pkg describe` call for **all** built-in packages in the plan.
OpenBSD's GHC 9.10.3 package reports a `ghc-internal` version that does
not match the exact registered version in the upstream bootstrap plan,
so the unpatched check rejects it. Compare `ghc-pkg list --global` with
the plan and inspect discrepancies before accepting a new bootstrap
package. The compiler version check and SHA-256 checks on downloaded
inputs remain in force.

`patches/ghc/common/patch-hadrian_hadrian_cabal` removes `-qg` from
Hadrian's RTS options because it is incompatible with the OpenBSD
bootstrap runtime.
`patches/ghc/common/patch-libraries_ghc-boot_GHC_BaseDir_hs` makes
ghc-boot use `base`'s `executablePath` when available and fall back to
`getExecutablePath` for the bootstrap compiler, whose `base` predates
OpenBSD `getexecpath(3)` support. The latter also lets the bootstrap GHC
locate its own top directory while building stage 1.

## Offline bootstrap inputs

`scripts/prepare-toolchain.pl` reads `sources/bootstrap.tsv` and stages
all Hadrian inputs in `_build/tarballs` under `ghc/` and all
cabal-install inputs in `_build/tarballs` under `cabal-install/`.
Manifest destinations under `hadrian/` map into the GHC tree and those
under `cabal-install/` map into the cabal-install tree.
Cache entries are named by their SHA-256 digest and verified on every
reuse. The script also checks that the staged records exactly match
every Hackage dependency and Cabal revision in both pinned plans,
including `src_sha256` and `cabal_sha256`.

During `scripts/build-ghc.sh` and `scripts/build-cabal.sh`, the bootstrap
scripts only see existing tarballs and the build environment clears
proxy bypass variables and sets invalid `http_proxy`/`https_proxy`
values for the bootstrap invocation. The tarball inventory and file
count are verified before and after bootstrap. The proxy settings
discourage unexpected downloads but cannot enforce network isolation.
`TOOLCHAIN_OFFLINE=1` makes the wrapper expose offline preparation; see
[offline builds](offline-builds.md) for the switch relationship. For a
disconnected build, provision prerequisites and caches first, then
isolate the guest from the network.

The GHC bootstrap plan has 22 Hackage dependencies and three local
packages (`hadrian`, `ghc-platform`, and `ghc-toolchain`). The
cabal-install plan uses 29 unique Hackage packages (some with multiple
components) and six local components across five packages. The source
trees, testsuite, and both plans are pinned in `sources/ghc.tsv`,
`sources/cabal-install.tsv`, `sources/bootstrap.tsv`, and
`sources/cabal-install.openbsd.json`.

## cabal-install bootstrap plan

The upstream cabal-install commit archive for `cabal-install-v3.16.1.0`
is pinned by commit `8d1f5a33662be0db0654061fb53fb00e3f4417e0` and
SHA-256 in `sources/cabal-install.tsv`. Its upstream plan targets a
compiler whose `base` is older than GHC 9.14.2's `base-4.22.1.0`. The
plan was adapted from an earlier OpenBSD Ports `devel/cabal-install`
3.16.1.0 plan; the pinned Ports reference commits now carry a newer
cabal-install, so this custom plan keeps `builtin` emptied and the local
packages from the tagged 3.16.1.0 source.

| Local package | Version | Component(s) |
| --- | --- | --- |
| `Cabal-syntax` | 3.16.1.0 | `lib:Cabal-syntax` |
| `Cabal` | 3.16.1.0 | `lib:Cabal` |
| `Cabal-hooks` | 3.16 | `lib:Cabal-hooks` |
| `cabal-install-solver` | 3.16.1.0 | `lib:cabal-install-solver` |
| `cabal-install` | 3.16.1.0 | `lib:cabal-install`, `exe:cabal` |

These are six local components across five packages; the
`cabal-install` package contributes both a library and the executable.
The adaptation keeps Hackage versions, revisions, flags, and SHA-256
digests pinned.

`patches/cabal-install/common/patch-cabal-install_cabal` and
`patch-cabal-install-solver_cabal` raise the `base <4.22` bounds to
`<4.23` so GHC 9.14.2 can build them. `patch-cabal-install_cabal` also
adapts the semaphore-compat bound to the 2.0 API.
`patch-semaphore_compat_v2` updates the job-control and project-building
call sites for semaphore-compat 2.0, and
`patch-bootstrap_bootstrap_py_ghc914` relaxes and asserts the HTTP
4000.4.1 base/time bounds while building the prepopulated bootstrap
inputs. `patch-bootstrap_bootstrap_py` changes Hackage URLs from HTTP to
HTTPS. Because all inputs are prepopulated and hash-checked, no network
request is made during the build.

## Stage boundaries and failure diagnosis

1. `scripts/bootstrap-toolchain.sh` checks the installed compiler and
   target. It removes any stale `prepared.info`, then runs
   `scripts/prepare-toolchain.pl`, which extracts GHC, its testsuite and
   Cabal sources, stages bootstrap inputs, replays the
   [patches](patches.md), checks both plans and rejects residual reject
   files. Only after `prepare-toolchain.pl` exits successfully does
   `bootstrap-toolchain.sh` write `TOOLCHAIN_WORKDIR/prepared.info`;
   `prepare-toolchain.pl` does not create that marker itself.
2. `scripts/build-ghc.sh` checks `prepared.info`, verifies the Hadrian
   tarball inventory, configures system libffi, GMP and iconv, and
   invokes `hadrian/bootstrap/bootstrap.py --no-archive` with the
   OpenBSD compiler and its plan. Hadrian builds `binary-dist-dir` with
   `--flavour=release --docs=none`. The script installs the staged
   bindist under the new prefix and checks its GHC version.
3. `scripts/build-cabal.sh` checks `prepared.info`, uses
   `TOOLCHAIN_PREFIX/bin/ghc` and `bootstrap/openbsd.json`, verifies the
   cabal-install tarball inventory, builds the executable, generates the
   manual with `cabal man --raw`, and installs the new `cabal` and
   `cabal.1` under the prefix. Both build scripts set `HOME` to a private
   `$TOOLCHAIN_WORKDIR/home` directory so host account state cannot affect
   the build. Inspect the first failed dependency and its revision when
   debugging a plan mismatch.
4. `scripts/build-toolchain.sh` records input digests and metadata after
   both installs. Only `scripts/validate-toolchain.sh` creates
   `validated.info`. Package the prefix only after this separate
   validation succeeds.

Set `KEEP_BUILD_DIR=1` before a diagnostic build to retain the source
trees. Use a fresh work directory and prefix for a retry. Preserve failed
logs and identify any owner of a prefix lock before cleanup. Return to
the [toolchain guide](toolchain.md) for native checks, packaging and
restore, and see the [source manifests](source-manifests.md) for input
records.
