# Architecture

This project builds the SimpleX Chat terminal client, SMP relay and XFTP
file server for OpenBSD outside the Ports tree. The unit of distribution
is one native package for one OpenBSD channel, architecture and storage
variant. All three programs travel together. See [installation and package
trust](packaging.md) to choose a download.

## Runtime components

The [Chat client](simplex-chat.md) connects to relays selected in its
configuration. The [SMP relay](smp-server.md) and [XFTP file server](xftp-server.md)
can run on different machines. Installing Chat does not require operating
either service.

```mermaid
flowchart LR
    C["Chat client"] -->|messages and file descriptions| S["SMP relay"]
    C -->|file chunks| X["XFTP server"]
    C --> D["Chat and agent databases"]
    S --> M["Queue and message stores"]
    X --> F["File metadata"]
    X -->|default| R["File store"]
    X -.->|optional IPC| W["XFTP worker"]
    W -->|opens files| R
```

The server and both variants reuse the pinned `haskell-openbsd` library
for typed pledge/unveil, process, credential and IPC helpers. The
experimental split starts the worker before the parent sandbox, transfers
regular-file descriptors over a bounded socket protocol and reaps the
worker on shutdown. SMP and Chat remain single unprivileged processes for
the reasons documented in [the privilege-separation
architecture](privsep-architecture.md).

In the experimental split, the worker opens files and returns
descriptors. The network process transfers the bytes. The two paths
to the store are alternatives. Neither the SMP relay nor the XFTP
worker needs access to a user's Chat profile.

## What identifies a build?

| Question | Authoritative input |
| --- | --- |
| Which upstream code? | Full commits and archive SHA-256 digests in `sources/chat.tsv` and `sources/mq.tsv`, plus the pinned `haskell-openbsd` component commit and digest. Each refresh resolves both official `master` branches once; the OpenBSD binding pin is reviewed separately. |
| Which version does each program report? | The upstream Cabal version. See the [Chat](chat-update.md) and [MQ](mq-update.md) reviews for the selected revisions. |
| Which OpenBSD distribution? | An annotated UTC date tag on the tested `main` commit. The first tag `YYYY-MM-DD` maps to `YYYYMMDD`. Revision `.1` maps to `p1`. |
| Which inputs can change between builds? | The OpenBSD kernel, system packages and available build infrastructure. Compare `BUILDINFO`, library reports, plans and test kernels, especially on current. |

The source timestamp in `sources/versions.tsv` normalizes archive times.
It can differ from the publication date. Hackage resolution uses the dated
`index-state` in `sources/common.project`; build metadata records it with
the resolved plans. To reconstruct a release, start with the tag and its
inputs. Refreshing `master` selects a new snapshot. See
[reproducibility](reproducibility.md) for cache requirements and limits.

## From a checkout to a release

The manual `native-release.yml` workflow uses the following sequence for
each selected architecture. A signing job can finish while upstream tests
are still running. Publication waits for the selected validation path.

```mermaid
flowchart TD
    A["Dispatched main commit"] --> B["Verify sources and replay patches"]
    B --> C["Private toolchain per OpenBSD channel"]
    C --> D["Build Chat and MQ in isolated projects"]
    C --> E["Run Chat, MQ and openbsd suites in separate guests"]
    D --> F["Check archives and unsigned native package"]
    F --> G["Sign package on a separate runner"]
    G --> H["Test signed package in a fresh OpenBSD guest"]
    E --> I["Validate 16 reports for amd64"]
    H --> I
    I --> J{"Publish enabled?"}
    J -->|amd64 matrix| L["Verify report set, packages and digests"]
    J -->|optional arm64 selected| K["Require non-emulated native arm64 reports"]
    K --> L
    L --> M["Create annotated tag, verify draft downloads and publish"]
```

A full amd64 run covers 8.0-stable and current, each with SQLite and
PostgreSQL, and publishes four packages plus one consolidated
`validation-amd64.json` report covering 16 suite invocations. A release
does not wait for arm64 when native arm64 infrastructure is unavailable.
The optional arm64 jobs run OpenBSD under QEMU CPU emulation on x86_64
after the complete amd64 matrix passes. Their reports are diagnostic
only: emulated arm64 output cannot satisfy publication. The current
workflow has no native arm64 runner or provenance path; implementing and
reviewing one is required before any arm64 package can publish.
Partial channel or backend dispatches run only the selected amd64 targets
and cannot publish. A run using a previous diagnostic toolchain bypasses
signing and cannot publish. The separate manual `toolchain.yml` workflow
exercises the compiler independently. See the [release runbook](release.md)
for dispatch controls and the [audit record](audit.md) for historical
results.

## Build and storage boundaries

1. **Compilers.** The guest starts with the OpenBSD GHC bootstrap package.
   The [private toolchain](toolchain.md) installs GHC 9.14.2 and
   cabal-install 3.16.1.0 under `TOOLCHAIN_PREFIX`. The build uses a
   validated compiler for its own architecture and channel.
2. **Sources.** `scripts/prepare-sources.pl` verifies digest-addressed
   archives, prepares fresh trees, applies numbered Cabal metadata revisions
   and replays the [patch series](openbsd-patches.md) in order. A reversed
   patch, offset, fuzz or reject fails preparation. PostgreSQL adds the
   `sources/postgresql.tsv` overlay.
3. **Programs.** `scripts/build.pl` uses separate Cabal directories, stores
   and plans for each profile and backend. Chat builds against the MQ
   revision in its own manifest. The standalone servers use the MQ main
   archive. Even when the two commits match, the package flags differ.
4. **Packaging.** `scripts/package-openbsd.sh` stages the runtime archive
   and produces a native package with `pkg_create`. The variants share
   installation paths and conflict. The package supplies the two `rc.d`
   scripts. The [service administrator](services.md) creates accounts,
   initializes private state and chooses listener ports.

| Variant | Chat executable | Standalone SMP and XFTP executables |
| --- | --- | --- |
| `sqlite` | SQLCipher-backed SQLite, no libpq | Memory and store logs, SQLCipher linkage, no libpq |
| `postgresql` | PostgreSQL through libpq, no SQLCipher | Memory and store logs plus optional PostgreSQL. Both libpq and SQLCipher remain linked because the server build retains the SQLite agent. |

The server INI file selects among the compiled storage modes. XFTP still
needs its on-disk file store when PostgreSQL holds file metadata. Database
selection and [process confinement](privilege-separation.md) are separate
decisions. Chat tests enable the vendored server modules for local fixtures.
Those test plans stay outside the shipping builds.

## Evidence delivered with a candidate

| Object | What to inspect |
| --- | --- |
| Native `.tgz` | Package name and architecture, dependencies, embedded signature for signed distributions, programs, manuals and services |
| Runtime `.tar.gz` | Program bytes and `share/simplex/` metadata, including `build-info.txt`, version and linkage reports, licenses, CycloneDX inventory and Cabal plans |
| Source `-source.tar.gz` | Prepared trees, pinned downloads, Hackage archives and checksums, patch series, scripts and copies of build metadata |
| Release assets | `PACKAGES`, `SOURCES.tsv`, per-target build information and inventories, SHA-256 and SHA-512 manifests, public key and architecture validation summaries for the signed workflow |

The [test inventory](test-inventory.md) defines what each suite exercises.
The [security guide](security.md) explains what the signature, manifests
and reports can establish and where independent review is still needed.
