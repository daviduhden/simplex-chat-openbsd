# Private OpenBSD toolchain

Build GHC 9.14.2 and cabal-install 3.16.1.0 once per OpenBSD channel
and architecture. Use a new private prefix for each target. The OpenBSD
GHC 9.10.3 package is only a [bootstrap input](bootstrap.md). Application
builders can [restore a validated archive](#restoring-and-using-a-packaged-toolchain)
without installing either Haskell tool from packages.

## Target matrix

`sources/versions.tsv` sets the stable release. `scripts/toolchain-common.sh`
checks the kernel, rejects root execution and requires any supplied
`TOOLCHAIN_CHANNEL` and `TOOLCHAIN_ARCH` to match the running guest.
The manual release workflow requires both backends on stable and current
for amd64. An amd64 release may publish without arm64 infrastructure.
Optional hosted arm64 jobs start only after the complete amd64 gate, but
their QEMU results are diagnostic and cannot publish.

## arm64 infrastructure review

The hosted workflow emulates arm64. To evaluate alternatives, inspect
the available runners with a repository administrator. Confirm host
authorization, operating system, CPU and virtualization support separately.

```sh
gh api repos/daviduhden/simplex-chat-openbsd/actions/runners --paginate \
    --jq '.runners[] | [.name, .os, .status] | @tsv'
```

- GitHub offers [Linux arm64 runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
  such as `ubuntu-24.04-arm`. The [runner image team's KVM assessment](https://github.com/actions/runner-images/issues/14062#issuecomment-5352403358)
  reports that hosted ARM runners do not expose nested KVM.
- The [pinned VM action](https://github.com/vmactions/openbsd-vm/blob/f1ca8bc8ecc5b6ef7218e5b914836e067e1546d3/README.md)
  lists OpenBSD 8.0 with `arch: aarch64` and recommends an x86_64 host.
  The hosted release path uses QEMU CPU emulation and the publish validator
  rejects those reports. Record the guest platform and host execution
  method separately in reports and release notes. A guest reporting
  `arm64` does not establish hardware coverage or publication evidence.
- On an authorized ARM host, record the host architecture and the
  accelerator actually used if the build runs in a VM. Keep physical,
  hardware-accelerated and emulated results distinguishable.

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

Install these packages on the bootstrap host.

- `ghc` (the OpenBSD 9.10.3 bootstrap package)
- `python%3` (Hadrian and cabal-install bootstrap scripts)
- `gmake`, `gtar--`, `autoconf%2.71`, `automake%1.16`, `metaauto` (Hadrian tools and binary
  distribution configure generation. The OpenBSD `metaauto` wrappers receive
  `AUTOCONF_VERSION=2.71` and `AUTOMAKE_VERSION=1.16`)
- `gmp`, `libffi`, `libiconv` (headers and shared libraries)
- `dos2unix` (line-ending normalization in source preparation)
- `xz` (GHC source decompression. OpenBSD base provides `gzip`)
- `bash` (auxiliary build scripts)

OpenBSD base provides `cc`, `perl`, `tar`, `patch`, `mktemp`, `ftp`, and
`pkg-config`. The `ftp` utility downloads pinned upstream inputs during maintenance and
`pkg-config` is used by the SimpleX build for libpq. `bootstrap-toolchain.sh`
verifies that `ghc --numeric-version` is exactly `9.10.3` before doing any
work.

See [application dependencies](building.md#prepare-the-openbsd-build-host)
for the packages required after the toolchain is ready.

## Environment

The bootstrap, build, validation, packaging, and restore scripts source
`scripts/toolchain-common.sh`. The disposable-guest `*.ksh` scripts are
separate entry points. Set these variables before starting a build.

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
one another. Paths are canonicalized. Paths with `..`, repeated separators, and symlink
components on existing path components are rejected. The scripts apply
`umask 077` to private work files, clear GHC/Cabal/loader/compiler/proxy
overrides before each stage, and set a scrubbed `PATH` with `/usr/local/bin`
first. Signal traps clean up staging/validation temporaries, and prefix locks
are released on failure. A stale lock left by an abrupt termination must be
removed only after confirming no matching build is running.

## Build and validation workflow

On an authorized stable builder, install prerequisites with `doas` and
run the remaining commands as an unprivileged user. On current, pass
`-Dsnap -U` to `pkg_add`. Start with a new prefix and work directory.

```ksh
doas pkg_add python%3 gmake gtar-- autoconf%2.71 automake%1.16 metaauto ghc \
    gmp libffi libiconv dos2unix xz bash
export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
sh scripts/build-toolchain.sh
sh scripts/validate-toolchain.sh
TOOLCHAIN_OUTPUT="$HOME/toolchain-out" sh scripts/package-toolchain.sh
```

The [bootstrap guide](bootstrap.md) describes the three build stages
and how their inputs are checked. After installing both tools,
`build-toolchain.sh` records kernel and target metadata, the source
manifests, the adapted Cabal plan, the common patch directories and
`input-sha256.txt` under `share/simplex-toolchain/`.

The GHC configure flags follow the official OpenBSD `lang/ghc` port.

```text
--with-ffi-includes=/usr/local/include --with-ffi-libraries=/usr/local/lib
--with-gmp-includes=/usr/local/include --with-gmp-libraries=/usr/local/lib
--with-iconv-includes=/usr/local/include --with-iconv-libraries=/usr/local/lib
--with-system-libffi CC=cc
```

The compiler and runtime also use
`-Wl,--no-execute-only`, `-Wl,-z,nobtcfi`, `-Qunused-arguments`, and
`-fno-ret-protector` for the RTS C objects. No `-z wxneeded`, `-fno-pie`, TLS
validation override, or global warning suppression is used.

`validate-toolchain.sh` requires metadata for the selected release, channel,
and architecture, checks `ghc`, `ghc-pkg`, `ghci`, and `cabal` availability
and exact compiler and package-tool versions, checks `ghc-pkg check`, verifies
that `ghc --print-libdir` resolves inside the prefix,
compiles and runs a Hello program in `TOOLCHAIN_WORKDIR` that also exercises
OpenBSD `executablePath` (`getexecpath(3)`), builds and runs an offline
GHC2024 Cabal executable that calls a C23 function through the FFI, and writes a validation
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
prefix. Verify the archive against its manifest with
`sha256 -C MANIFEST ARCHIVE` on OpenBSD before extraction.

## Restoring and using a packaged toolchain

```ksh
sh scripts/restore-toolchain.sh /path/to/toolchain-artifact "$HOME/simplex-toolchain"
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" sh scripts/validate-toolchain.sh
```

Use [the application build procedure](building.md#build-one-target)
after validating the restored prefix. The archive is target-specific.
Keep its checksum and provenance with the build records.

## Manual GitHub workflows

`toolchain.yml` builds and packages the toolchain on stable and current
amd64 guests. A separate job restores each archive under a different
prefix in a fresh guest and validates it. The workflow has read-only
access. [Run 51489420527](https://github.com/daviduhden/simplex-chat-openbsd/actions/runs/51489420527)
covered those two targets at
`a99f5a1510ca127176dff5548fef1fce2c9bc3ed` only.

`native-release.yml` prepares the private toolchain per target through
the shared build action. The application jobs restore and validate
the matching archive before using it. Amd64 publication requires the full
amd64 matrix; optional hosted arm64 QEMU jobs are diagnostic only and
cannot publish. See [the release runbook](release.md) and the
[test inventory](test-inventory.md) for required evidence. Neither
workflow starts automatically.
