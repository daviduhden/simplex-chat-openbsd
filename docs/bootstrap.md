# Bootstrapping the toolchain

GHC 9.14.2 requires a bootstrap compiler of at least GHC 9.10. It ships a
bundled Hadrian bootstrap plan,
`hadrian/bootstrap/plan-bootstrap-9_10_3.json`, for the OpenBSD 9.10.3 package.
The private toolchain uses that package only while building Hadrian and GHC.
The final GHC 9.14.2 and cabal-install 3.16.1.0 are installed from source into
`TOOLCHAIN_PREFIX`.

## OpenBSD bootstrap GHC

`scripts/bootstrap-toolchain.sh` runs `ghc --numeric-version` and requires
exactly `9.10.3`. It also requires `ghc-pkg` and rejects root execution. The
OpenBSD GHC 9.10.3 package is the preferred bootstrap because its package set,
C library dependencies, W^X behavior, and supported OpenBSD architectures match
this project. The scripts do not use GHCup or a downloaded binary bindist.

The OpenBSD port patch in
`patches/ghc/common/patch-hadrian_bootstrap_bootstrap_py` relaxes the
bootstrap plan's `check_builtin` `ghc-pkg describe` check. OpenBSD's GHC 9.10.3
package reports a `ghc-internal` version that does not match the exact
registered version in the upstream bootstrap plan, so the unpatched check
rejects a compatible bootstrap compiler. `bootstrap.py` still verifies every
Hackage tarball and Cabal revision SHA-256 against the pinned plan.

`patches/ghc/common/patch-hadrian_hadrian_cabal` removes `-qg` from Hadrian's
RTS options because it is incompatible with the OpenBSD bootstrap runtime.
`patches/ghc/common/patch-libraries_ghc-boot_GHC_BaseDir_hs` makes ghc-boot use
`base`'s `executablePath` when available and fall back to `getExecutablePath`
for the bootstrap compiler, whose `base` predates OpenBSD `getexecpath(3)`
support. The latter also lets the bootstrap GHC locate its own top directory
while building stage 1.

## Offline bootstrap inputs

`scripts/prepare-toolchain.pl` reads `sources/bootstrap.tsv` and stages all
Hadrian inputs in `_build/tarballs` under `ghc/` and all cabal-install inputs
in `_build/tarballs` under `cabal-install/`. Record destinations are relative
to the corresponding source root; cache entries are named by their SHA-256
digest and verified on every reuse. The script also checks that the staged
records exactly match every Hackage dependency and Cabal revision in both
pinned plans, including `src_sha256` and `cabal_sha256`.

During `build-ghc.sh` and `build-cabal.sh`, the bootstrap scripts only see
existing tarballs and the build environment clears proxy bypass variables and
sets invalid `http_proxy`/`https_proxy` values for the bootstrap invocation.
The tarball inventory and file count are verified before and after bootstrap.
If an input were missing, bootstrap would fail instead of silently downloading.
`TOOLCHAIN_OFFLINE=1` additionally makes source preparation fail rather than
fetching missing pinned inputs.

The GHC bootstrap plan has 22 Hackage dependencies and three local packages
(`hadrian`, `ghc-platform`, and `ghc-toolchain`); the cabal-install plan uses
29 unique Hackage packages (with some multiple components) and six local
components from the cabal-install source tree. The source trees, testsuite,
and both plans are pinned in `sources/ghc.tsv`, `sources/cabal-install.tsv`,
`sources/bootstrap.tsv`, and `sources/cabal-install.openbsd.json`.

## cabal-install bootstrap plan

The upstream cabal-install tag archive for `cabal-install-v3.16.1.0` is pinned
by commit `8d1f5a33662be0db0654061fb53fb00e3f4417e0` and SHA-256 in
`sources/cabal-install.tsv`. Its upstream plan targets a compiler whose `base`
is older than GHC 9.14.2's `base-4.22.1.0`. The plan was adapted from the
OpenBSD ports `devel/cabal-install` 3.16.1.0 plan with `builtin` emptied and the
local packages kept from the tagged source:

- `Cabal-syntax` 3.16.1.0
- `Cabal` 3.16.1.0
- `Cabal-hooks` 3.16
- `cabal-install-solver` 3.16.1.0
- `cabal-install` 3.16.1.0

The adaptation keeps Hackage versions, revisions, flags, and SHA-256 digests
pinned. `patches/cabal-install/common/patch-cabal-install_cabal` and
`patch-cabal-install-solver_cabal` raise the `base <4.22` bounds to `<4.23` so
GHC 9.14.2 can build them; `patch-cabal-install_cabal` also adapts the
semaphore-compat bound to the 2.0 API. `patch-semaphore_compat_v2` updates the
job-control and project-building call sites for semaphore-compat 2.0, and
`patch-bootstrap_bootstrap_py_ghc914` relaxes and asserts the HTTP 4000.4.1
base/time bounds while building the prepopulated bootstrap inputs.
`patch-bootstrap_bootstrap_py` changes Hackage URLs from HTTP to HTTPS; because
all inputs are prepopulated and hash-checked, no network request is made
during the build.

## Bootstrap command flow

```text
bootstrap-toolchain.sh
  -> perl scripts/prepare-toolchain.pl WORK/source CACHE CHANNEL ARCH
  -> writes WORK/prepared.info

build-ghc.sh
  -> check ghc --numeric-version == 9.10.3
  -> ./configure ... (OpenBSD port flags)
  -> python3 hadrian/bootstrap/bootstrap.py --no-archive -w $(command -v ghc) \
         -d hadrian/bootstrap/plan-bootstrap-<ghc-bootstrap>.json
  -> _build/bin/hadrian --docs=none --flavour=release ... binary-dist-dir
  -> install bindist bin/, lib/, and available share/, docs/, man/ into TOOLCHAIN_PREFIX

build-cabal.sh
  -> python3 bootstrap/bootstrap.py -w PREFIX/bin/ghc -d bootstrap/openbsd.json
  -> install _build/bin/cabal and cabal.1 into TOOLCHAIN_PREFIX
```

The bootstrap compiler is never copied into `TOOLCHAIN_PREFIX`; only the built
GHC 9.14.2 and cabal-install 3.16.1.0 executables and libraries are installed
there. `build-ghc.sh` validates the target marker and installs under a prefix
lock; `build-cabal.sh` verifies GHC before compiling and validates cabal only
after installation. Both scripts clean staging and locks on failure and write
the prepared metadata and validation marker atomically. The 13 toolchain
patches (eight GHC and five cabal-install) replay with zero fuzz and offset.
