# Architecture

This repository builds and packages SimpleX Chat and SimpleXMQ for OpenBSD
without using the OpenBSD Ports tree or installed `ghc` and `cabal-install`
packages. It is a reproducible source-preparation and native-build pipeline,
not a Ports overlay.

## Repository layout

- `sources/` pins every downloaded archive, Git commit, SHA-256 digest, archive
  layout, and numbered Hackage Cabal revision. `versions.tsv` holds shared
  versions and the default deterministic source timestamp.
- `patches/` contains reviewed unified diffs for GHC, cabal-install, Chat, and
  standalone SimpleXMQ. Patch groups are applied in deterministic order with
  zero fuzz and zero offset.
- `scripts/` contains the source-preparation, toolchain build, native build,
  artifact verification, publication, packaging, and guest-provisioning tools.
- `tests/` contains behavior and regression tests that do not compile upstream
  software or require network access.
- `man/` and `rc.d/` are installed into runtime artifacts and the packaged
  service layouts documented in [services.md](services.md).
- `docs/` is copied into both runtime and source artifacts. The repository's
  own scripts and documentation are licensed under the root `LICENSE`; upstream
  notices are preserved in each source tree.

## Build pipeline

```text
sources/*.tsv + patches/*
        |
        v
scripts/prepare-sources.pl  (verified cache, archive checks, zero-fuzz patch replay)
        |
        +--> Chat prepared tree (SQLite or PostgreSQL project)
        +--> SimpleXMQ prepared tree (server flags, memory/store-log/PostgreSQL)
        |
        v
scripts/build.pl  (private GHC/cabal-install toolchain, isolated Cabal dirs)
        |
        +--> bin/simplex-chat, bin/smp-server, bin/xftp-server
        +--> man/, rc.d/, build-info.txt, licenses.txt, SBOM, plans, ldd reports
        |
        v
runtime and source tarballs + sha256(1) manifest
        |
        v
scripts/publish.pl  (strict archive allowlists and cross-variant checks)
        |
        v
manual GitHub release job (opt-in boolean input)
```

The private toolchain follows the same verified-input model:

```text
scripts/bootstrap-toolchain.sh
  -> scripts/prepare-toolchain.pl  (GHC, testsuite, cabal-install, bootstrap plans)
scripts/build-toolchain.sh
  -> scripts/build-ghc.sh          (Hadrian build into TOOLCHAIN_PREFIX)
  -> scripts/build-cabal.sh        (cabal-install with private GHC)
scripts/validate-toolchain.sh      (version, package db, offline Cabal smoke test)
scripts/package-toolchain.sh       (validated marker + archive + sha256 manifest)
```

## Storage variants

Chat chooses SQLite/SQLCipher or PostgreSQL at compile time, so each backend is
a separate executable. The standalone SMP and XFTP servers in the `sqlite`
variant support memory and append-only store-log storage only. The `postgresql`
standalone server variant keeps memory and store-log modes and adds optional
PostgreSQL storage at runtime; the Chat PostgreSQL executable uses PostgreSQL
exclusively. No variant is allowed to silently load both SQLite/SQLCipher and
libpq in the wrong place: `build.pl` and `publish.pl` check dynamic linkage for
all three executables.

The Cabal projects are isolated per profile and backend. Each prepared tree
gets its own `cabal.project.local`, Cabal directory, store, plan, downloaded
tarball cache, and output metadata. `prepare-sources.pl` removes upstream
`source-repository-package` directives by replaying the pinned local-package
patch, and applies numbered Hackage revisions before patch replay.

## Trust boundaries

- Downloaded inputs are addressed by SHA-256 and verified before extraction;
  archive member paths, duplicates, links, modes, and special files are checked
  before use.
- Upstream source trees are patched without fuzz or offset; residual `.rej`
  and `.orig` files fail preparation.
- `ghc` and `cabal` must resolve from `TOOLCHAIN_PREFIX/bin` and report the
  exact pinned versions; the GHC library directory must remain under the same
  private prefix.
- Local builds run as an unprivileged user. Build guests use a dedicated
  unprivileged `simplexbuild` account, while services run as separate service
  accounts.
- Release publication is the only write-capable workflow job and requires an
  explicit `publish` dispatch input on an existing tag. All repository-authored
  workflows use `workflow_dispatch` only.
- The server `start` paths are sandboxed with typed `pledge(2)` and `unveil(2)`
  bindings from the pinned `haskell-openbsd` package; administrative commands
  and the Chat client are intentionally outside that static policy. An
  experimental opt-in XFTP file worker can hold the file-store access in a
  separate freshly executed pledged process. See
  [privilege-separation.md](privilege-separation.md) and
  [services.md](services.md).

## Platform matrix

| OpenBSD | amd64 | arm64 |
| --- | --- | --- |
| 8.0-stable | Hosted manual workflow; validated by native runs at the baseline commit | Operator-provided OpenBSD host; scripts only |
| -current | Hosted manual workflow; validated by native runs at the baseline commit | Operator-provided OpenBSD host; scripts only |

The hosted workflows boot disposable amd64 guests with vmactions. arm64 builds
and validations must run on an operator-provided OpenBSD arm64 host using the
same scripts; an amd64 result is never evidence for arm64. Native runtime,
PostgreSQL migration, sandbox, and functional validation remain separate gates
described in [native-validation.md](native-validation.md).
