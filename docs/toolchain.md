# Private OpenBSD toolchain

The SimpleX binaries are built with a private toolchain built from pinned
sources: GHC 9.14.2 and cabal-install 3.16.1.0. The toolchain is installed only
under `TOOLCHAIN_PREFIX`; it never replaces the OpenBSD `ghc` or
`cabal-install` packages, uses GHCup, or installs files in `/usr/local`. The
OpenBSD GHC 9.10.3 package is used only as the bootstrap compiler.

The source records live in `sources/ghc.tsv`, `sources/cabal-install.tsv`,
`sources/bootstrap.tsv`, and `sources/toolchain.tsv`; the shared version
constants are in `sources/versions.tsv`. The adapted cabal-install bootstrap
plan is `sources/cabal-install.openbsd.json`. The GHC and cabal patch series
are described in [openbsd-patches.md](openbsd-patches.md).

## Target matrix

The hosted workflows start on amd64. The release workflow then targets arm64,
which still needs native validation on both OpenBSD 8.0-stable and
OpenBSD-current. `sources/versions.tsv` sets the stable release.
`scripts/toolchain-common.sh` checks the kernel, rejects root execution,
and requires any supplied `TOOLCHAIN_CHANNEL` and `TOOLCHAIN_ARCH` values
to match the running system.

## arm64 infrastructure review

On December 27, 2026, the repository reported zero self-hosted runners
through `gh api repos/daviduhden/simplex-chat-openbsd/actions/runners --jq .total_count`.
No authorized OpenBSD arm64 host was identified. The following distinctions
matter when selecting infrastructure.

- GitHub offers [Linux arm64 runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
  such as `ubuntu-24.04-arm`. The [runner image team's KVM assessment](https://github.com/actions/runner-images/issues/14062#issuecomment-5352403358)
  reports that hosted ARM runners do not expose nested KVM.
- The [pinned VM action](https://github.com/vmactions/openbsd-vm/blob/f1ca8bc8ecc5b6ef7218e5b914836e067e1546d3/README.md)
  lists OpenBSD 8.0 with `arch: aarch64` and recommends an x86_64 host.
  That QEMU configuration emulates the guest CPU. It cannot provide native
  arm64 release evidence. A guest reporting `machine` as `arm64` alone
  cannot establish how the host executed its instructions.
- Use an authorized disposable OpenBSD arm64 machine. For a virtualized
  target, record the ARM host architecture and verify hardware acceleration
  before starting the build. Require the selected accelerator explicitly
  and abort if it is unavailable. The hosted fallback uses QEMU and
  explicitly labels emulation in the reports and release notes.

### Package availability

The official aarch64 package indexes listed these versions on December 27,
2026. These are repository observations. Record the installed versions and
shared libraries separately for every guest, especially on current.

| Input | [8.0](https://cdn.openbsd.org/pub/OpenBSD/8.0/packages/aarch64/SHA256) | [Snapshots](https://cdn.openbsd.org/pub/OpenBSD/snapshots/packages/aarch64/SHA256) |
| --- | --- | --- |
| Bootstrap GHC | 9.10.3p0 | 9.10.3p0 |
| GMP | 6.3.0p0 | 6.3.0p0 |
| libffi | 3.8.0 | 3.8.3 |
| libiconv | 1.19 | 1.19 |
| SQLCipher | 4.19.0 | 4.21.0 |
| PostgreSQL client and server | 18.6 | 18.7 |
| zstd | 1.5.7p0 | 1.6.0 |

Use the platform name from `machine` for toolchain metadata and archive
names. Use the package architecture from `machine -a` for the packing list.
For OpenBSD arm64 the expected values are `arm64` and `aarch64`.

### Native acceptance checks

1. On each channel, save `sysctl -n kern.version`, `machine`, `machine -a`
   and `pkg_info -a`. Verify that the bootstrap package reports
   `ghc --numeric-version` as `9.10.3`. Inspect `ghc --info` and
   `ghc-pkg list --global` before using Hadrian's 9.10.3 plan.
2. Build the private GHC and cabal-install from the reviewed inputs
   below. The local Cabal and Cabal-syntax components both use 3.16.1.0.
   Record the target, compiler settings, package database and linker
   output. Check that the RTS and linker flags work on this architecture.
3. Package the validated toolchain and restore it under a different
   prefix on a clean system with the same architecture and channel.
   Repeat `validate-toolchain.sh`, including the executable path and
   offline GHC2024/C23 FFI tests. Require the application builds to
   exercise Template Haskell and hsc2hs as well.
4. Run both backends through the [native checks](native-validation.md).
   Workflow artifact names include the architecture. `scripts/publish.pl`
   checks arm64 metadata, package architecture and filenames.
   Keep the package signing keys outside the build environment.

## Required OpenBSD packages

Build-time packages on the OpenBSD host are:

- `ghc` (the OpenBSD 9.10.3 bootstrap package)
- `python%3` (Hadrian and cabal-install bootstrap scripts)
- `gmake`, `gtar--`, `autoconf%2.71`, `automake%1.16`, `metaauto` (Hadrian tools and binary
  distribution configure generation; the OpenBSD `metaauto` wrappers receive
  `AUTOCONF_VERSION=2.71` and `AUTOMAKE_VERSION=1.16`)
- `gmp`, `libffi`, `libiconv` (headers and shared libraries)
- `dos2unix` (line-ending normalization in source preparation)
- `xz` (GHC source decompression; OpenBSD base provides `gzip`)
- `bash` (auxiliary build scripts)

OpenBSD base provides `cc`, `perl`, `tar`, `patch`, `mktemp`, `ftp`, and
`pkg-config`; `ftp` downloads pinned upstream inputs during maintenance and
`pkg-config` is used by the SimpleX build for libpq. `bootstrap-toolchain.sh`
verifies that `ghc --numeric-version` is exactly `9.10.3` before doing any
work.

SimpleX runtime/build packages for the target backend are `gmp`, `libffi`,
`libiconv`, `sqlcipher`, `zstd`, `dos2unix`, `curl` for Cabal's HTTPS
transport, and `gtar--` for GNU-format release archives, plus
`postgresql-client` for PostgreSQL builds. SimpleX build jobs
do not install `ghc` or `cabal-install`. The validation smoke project is
compiled with `default-language: GHC2024` and a C23 C source linked through the
FFI, exercising the language and C compilation surface used by the pinned
`haskell-openbsd` package and its `openbsd80` flag.

## Environment

The bootstrap, build, validation, packaging, and restore scripts source
`scripts/toolchain-common.sh`; the disposable-guest `*.ksh` scripts are
separate entry points. The toolchain environment variables are:

| Variable | Default | Meaning |
| --- | --- | --- |
| `TOOLCHAIN_PREFIX` | `$HOME/simplex-toolchain` | Absolute private installation prefix for GHC and cabal-install. |
| `TOOLCHAIN_WORKDIR` | `/var/tmp/simplex-toolchain-<user>` | Scratch directory for prepared sources, validation, and temporary files. |
| `TOOLCHAIN_CACHE` | `$HOME/simplex-toolchain-cache` | Digest-addressed cache of archives and Cabal revisions. |
| `TOOLCHAIN_OUTPUT` | `$TOOLCHAIN_WORKDIR/output` | Directory for the packaged toolchain archive and checksum. |
| `TOOLCHAIN_CHANNEL` | detected from the kernel | Must be `stable` or `current` and match the running kernel. |
| `TOOLCHAIN_ARCH` | detected with `machine` | Must be `amd64` or `arm64` and match the host. |
| `TOOLCHAIN_OFFLINE` | `0` | Set to `1` to require every input to exist in `TOOLCHAIN_CACHE`. |
| `GHC_BUILD_JOBS` | `2` | Hadrian parallelism, integer 1 through 99. |
| `CABAL_BUILD_JOBS` | `2` | cabal-install bootstrap parallelism, integer 1 through 99. |
| `KEEP_BUILD_DIR` | `0` | Set to `1` to keep prepared source trees after a successful build. |

`TOOLCHAIN_PREFIX`, `TOOLCHAIN_WORKDIR`, and `TOOLCHAIN_CACHE` must not contain
one another. Paths are canonicalized; `..`, repeated separators, and symlink
components on existing path components are rejected. The scripts apply
`umask 077` to private work files, clear GHC/Cabal/loader/compiler/proxy
overrides before each stage, and set a scrubbed `PATH` with `/usr/local/bin`
first. Signal traps clean up staging/validation temporaries, and prefix locks
are released on failure; a stale lock left by an abrupt termination must be
removed only after confirming no matching build is running.

## Build and validation workflow

Run as an unprivileged OpenBSD user:

```ksh
doas pkg_add python%3 gmake gtar-- autoconf%2.71 automake%1.16 metaauto ghc \
    gmp libffi libiconv dos2unix xz bash
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
sh scripts/build-toolchain.sh
sh scripts/validate-toolchain.sh
TOOLCHAIN_OUTPUT="$HOME/toolchain-out" sh scripts/package-toolchain.sh
```

`scripts/check-static.sh` runs syntax checks for shell, Perl, and Perl module
files, manifest/package/plan consistency checks, the test suite, `rc.d`
shellcheck, and `mandoc -T lint` when installed, plus `shellcheck` and
`actionlint` for scripts and workflows. `STRICT_TOOLS=1` requires the optional
linters in the environment. `scripts/run-native-tests.sh` runs the validation
suite manually on OpenBSD and, when `SIMPLEX_BIN_DIR` is set, also checks
`--version`, `--help`, and `ldd` for the three SimpleX binaries.
`scripts/build-toolchain.sh` orchestrates three stages:

1. `bootstrap-toolchain.sh` verifies the OpenBSD 9.10.3 bootstrap compiler and
   runs `scripts/prepare-toolchain.pl`. Source preparation verifies every
   archive and Cabal revision against the manifests, rejects unsafe archive
   members and symlinks, extracts GHC, its testsuite, and cabal-install, stages
   all Hadrian and cabal-install bootstrap tarballs under `_build/tarballs`,
   verifies the staged files against both bootstrap plans (using the plan
   matching `ghc-bootstrap`, currently `plan-bootstrap-9_10_3.json`), normalizes
   line endings outside `_build/tarballs`, and applies patches in deterministic
   `common`, architecture, then channel order with zero fuzz and zero offsets.
   Residual `.rej` and `.orig` files are rejected.
2. `build-ghc.sh` checks `prepared.info` against the selected target, verifies
   the bootstrap tarball set before and after bootstrap, runs GHC's configure
   script with the OpenBSD port flags, bootstraps Hadrian from the prepopulated
   tarballs with the OpenBSD 9.10.3 compiler, runs Hadrian with
   `--flavour=release --docs=none`, and installs the relocatable binary
   distribution `bin/`, `lib/`, and available `share/`, `docs/`, and `man/`
   directories into the new private prefix under a lock. There is no global
   install and the prefix must not already exist.
3. `build-cabal.sh` verifies GHC and `prepared.info` first, then builds
   cabal-install 3.16.1.0 from the prepared tree using the private GHC 9.14.2
   and the prepopulated bootstrap tarballs, generates the manual page before
   installing, installs `cabal` and `cabal.1` atomically into the same prefix,
   and checks the version.

The GHC configure flags follow the official OpenBSD `lang/ghc` port:

```text
--with-ffi-includes=/usr/local/include --with-ffi-libraries=/usr/local/lib
--with-gmp-includes=/usr/local/include --with-gmp-libraries=/usr/local/lib
--with-iconv-includes=/usr/local/include --with-iconv-libraries=/usr/local/lib
--with-system-libffi CC=cc
```

The OpenBSD port's linker and RTS options are also applied:
`-Wl,--no-execute-only`, `-Wl,-z,nobtcfi`, `-Qunused-arguments`, and
`-fno-ret-protector` for the RTS C objects. No `-z wxneeded`, `-fno-pie`, TLS
validation override, or global warning suppression is used.

`validate-toolchain.sh` requires metadata for the selected release, channel,
and architecture, checks exact `ghc`/`ghc-pkg`/`cabal` versions, checks
`ghc-pkg check`, verifies that `ghc --print-libdir` resolves inside the prefix,
compiles and runs a Hello program in `TOOLCHAIN_WORKDIR` that also exercises
OpenBSD `executablePath` (`getexecpath(3)`), builds and runs a trivial Cabal
package offline with package repositories disabled, and writes a validation
marker containing the build-info digest and a deterministic digest of the
installed compiler entry points, settings, and registered package
configuration. `package-toolchain.sh` recomputes that digest and refuses a
stale or modified prefix. All temporary files stay under `TOOLCHAIN_WORKDIR`.

`package-toolchain.sh` requires the validation marker to match the current
prefix metadata and writes

```text
toolchain-openbsd-<release>-<channel>-<arch>-ghc-9.14.2-cabal-install-3.16.1.0.tar.gz
toolchain-openbsd-<release>-<channel>-<arch>-ghc-9.14.2-cabal-install-3.16.1.0.tar.gz.sha256
```

The archive stores the prefix contents relative to `.`, including
`share/simplex-toolchain/build-info.txt`, the pinned manifests, the adapted
cabal-install plan, and both patch directories. The GHC `bin/` and `lib/`
directories are siblings with relative symlinks, so the extracted tree works
under a different directory and does not contain wrapper scripts tied to the
build prefix. `scripts/restore-toolchain.sh` verifies exactly one archive and
manifest, checks archive member names, types, modes, and symlink targets
before extraction, validates the extracted tree, and moves it into a new
prefix; verify the archive against its manifest with
`sha256 -C MANIFEST ARCHIVE` on OpenBSD before extraction.

## Restoring and using a packaged toolchain

```ksh
sh scripts/restore-toolchain.sh /path/to/toolchain-artifact "$HOME/simplex-toolchain"
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" sh scripts/validate-toolchain.sh
```

`scripts/build.pl` accepts `TOOLCHAIN_PREFIX` and prepends its `bin` directory
to a scrubbed `PATH`. It resolves `ghc` and `cabal` from that directory,
rejects executables from any other location, requires exactly GHC 9.14.2 and
cabal-install 3.16.1.0, verifies that the GHC library directory stays under
that prefix, and records both versions and the pinned toolchain source digests
in each variant's `share/simplex/build-info.txt`. Package archives use the
deterministic `source-date-epoch` value (or an explicitly supplied
`SOURCE_DATE_EPOCH`) for normalized member timestamps; the toolchain archive
records its own build metadata and is not claimed to be bit-for-bit identical.

## Manual GitHub workflows

`.github/workflows/toolchain.yml` is manually triggered with
`workflow_dispatch` only. Its `static` job runs `scripts/check-static.sh` and
unit tests on the runner. Its `build-toolchain` matrix uses the local composite
action `.github/actions/build-toolchain` to run stable and current amd64
guests, build the toolchain as the unprivileged `simplexbuild` account,
validate it, package it, and upload the archive as a read-only workflow
artifact. The separate `validate-toolchain` matrix downloads that archive into
a fresh OpenBSD guest, checks the SHA-256 manifest, restores it under a
different private prefix path, and runs `validate-toolchain.sh`. No release job
or write permission is present in that workflow.
[Toolchain run 51489420527](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/51489420527)
built and restored the amd64 toolchains for both channels at
`a99f5a1510ca127176dff5548fef1fce2c9bc3ed`. That historical result
applies only to those two targets and that commit.

`.github/workflows/native-release.yml` first runs a read-only `preflight` job
with static validation, script tests, and early tag validation, then a
`prepare-toolchain` matrix that builds and packages the same toolchain for
each channel through the shared composite action. Each `build` job validates
the tag before downloading the matching channel toolchain artifact, restores
it into the unprivileged builder's private prefix, validates it, and runs
`scripts/build.pl` without installing OpenBSD `ghc` or `cabal-install`
packages. Only the explicit `publish` job has write permission, and release
publication remains manual.
Hosted jobs target amd64 only; arm64 uses an operator-provided OpenBSD host.
Every action is pinned to an immutable commit and every trigger is
`workflow_dispatch` only.
