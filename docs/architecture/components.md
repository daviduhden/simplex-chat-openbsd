# Components and boundaries

The distribution installs three programs, their manual pages and two
`rc.d` scripts from one package. This page describes runtime
responsibilities, build and storage boundaries, and the evidence shipped
with a candidate. See the [architecture overview](overview.md) and
[privilege matrix](../security/privilege-matrix.md) for build identity
and per-process authority.

## Runtime components

| Component | Responsibility |
| --- | --- |
| `simplex-chat` | Interactive terminal client under the caller's account. It owns profile and agent databases, attachments, archives, exports, SOCKS/DNS and relay connections. It runs outside the server sandbox and has no daemon-style process split. |
| `smp-server` | One unprivileged process under `_simplexsmp`. It handles listeners, protocol and connections, in-memory STM stores, store logs, optional PostgreSQL, web pages, NAMES resolution, proxying and control. |
| `xftp-server` default | One unprivileged process under `_simplexxftp`. It handles listeners, TLS, metadata, optional PostgreSQL, web pages and direct file-store access and streaming. |
| `xftp-server` split parent | Experimental `SIMPLEX_PRIVSEP=1` mode. The parent handles network, TLS, metadata, PostgreSQL, web and file streaming. It never unveils the file-store root and receives regular-file descriptors from its worker. It shares the worker's UID. |
| `xftp-server` file worker | Freshly executed `xftp-server --privsep-file-worker 3 ROOT` image. It opens, checks and removes entries under the canonical store root and sends descriptors. It has no Internet, DNS, `exec`, `error` or `proc` promises. |
| Server administration | `init`, `cert`, `delete` and `database` commands run outside the serving policy with caller privileges. Setup and renewal should use the service account with `umask 077`; certificate commands invoke `/usr/bin/openssl`. |

The worker is opt-in and fail-closed: unset, empty or `0` values of
`SIMPLEX_PRIVSEP` select direct storage, `1` selects the split, and other
values abort startup. Once selected, a missing or failed worker is a hard
error and there is no direct fallback. The default `rc.d` service does
not enable the split. See
[privilege-separation architecture](privilege-separation.md) and
[IPC](ipc.md) for lifecycle and protocol details.

## Build and storage boundaries

1. **Compilers.** A guest starts with the OpenBSD GHC 9.10.3 bootstrap
   package. The [private toolchain](../building/toolchain.md) installs
   GHC 9.14.2 and cabal-install 3.16.1.0 under `TOOLCHAIN_PREFIX` for
   one channel and architecture. Builds use only the validated compiler
   for their target.
2. **Sources.** `scripts/prepare-sources.pl` verifies digest-addressed
   archives, prepares fresh trees, applies numbered Cabal metadata
   revisions and replays the [patch series](../building/patches.md) in
   order. A reversed patch, offset, fuzz or reject fails preparation.
   PostgreSQL builds add the `sources/postgresql.tsv` overlay.
3. **Programs.** `scripts/build.pl` uses separate Cabal directories,
   stores and plans for each profile and backend. Chat builds against the
   MQ revision in its own manifest; the standalone servers use the MQ
   main archive. Package flags differ even when the two commits match.
4. **Packaging.** `scripts/package-openbsd.sh` stages the runtime archive
   and creates an unsigned native package with `pkg_create`. The variants
   share installation paths and conflict. The package supplies both
   `rc.d` scripts. An administrator creates service accounts, initializes
   private state and chooses listener ports; see
   [service administration](../administration/services.md).

| Variant | Chat executable | Standalone SMP and XFTP executables |
| --- | --- | --- |
| `sqlite` | SQLCipher-backed SQLite, no libpq | Memory and store logs, SQLCipher linkage, no libpq |
| `postgresql` | PostgreSQL through libpq, no SQLCipher | Memory and store logs plus optional PostgreSQL. Both libpq and SQLCipher remain linked because the server build retains the SQLite agent. |

The server INI file selects among compiled storage modes. XFTP still
needs its on-disk file store when PostgreSQL holds file metadata.
Database selection and [process confinement](privilege-separation.md)
are separate decisions. Chat tests enable vendored server modules for
local fixtures; those test plans stay outside shipping builds.

## Evidence delivered with a candidate

| Object | What to inspect |
| --- | --- |
| Native `.tgz` | Package name and architecture, dependencies, embedded signify signature for signed distributions, program binaries, manual pages, `rc.d` scripts and `/usr/local/share/simplex` metadata and bundled guides. |
| Runtime `.tar.gz` | Program bytes and `share/simplex/` metadata, including `build-info.txt`, per-program version and linkage reports, licenses, CycloneDX inventory (`sbom.cdx.json`), Cabal plans, source manifests and bundled documentation. |
| Source `-source.tar.gz` | Prepared trees, pinned downloads, Hackage archives and checksums, patch series, scripts, manuals, services, documentation and copies of build metadata. |
| Release assets | Signed amd64 native packages (unsigned only for the historical 2026-12-27 release), `PACKAGES`, `SOURCES.tsv`, per-target `.BUILDINFO` and `.cdx.json` inventories, `SHA256`, `SHA512`, the public key, `INSTALL.md`, and validation summaries. `validation-amd64.json` is required for publication; `validation-arm64.json` is publishable only from non-emulated native validation, and hosted QEMU arm64 output is diagnostic only. |

The [testing guide](../development/testing.md) defines suite coverage and
native entry points. The [release evidence](../development/release-evidence.md)
describes completed runs and their limits. The
[security overview](../security/overview.md) and
[supply-chain guide](../security/supply-chain.md) explain what the
signature, manifests and reports establish and where independent review
is still required.
