# Documentation

This index covers the independent SimpleX Chat and SimpleXMQ packages for
OpenBSD. Choose the guide for your task. Guides under `docs/` describe
the current `main` branch and the next rolling release; the
[latest release](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest)
and its [release evidence](development/release-evidence.md) describe the
published packages. Installed packages place these guides under
`/usr/local/share/simplex/docs`.

## Getting started

| Task | Guide |
| --- | --- |
| Check OpenBSD, architecture, and storage requirements | [Requirements](getting-started/requirements.md) |
| Select, verify, install, or remove a package | [Installation](getting-started/installation.md) |
| Run Chat or start a relay for the first time | [Quick start](getting-started/quick-start.md) |
| Upgrade, roll back, or replace an installation | [Upgrading](getting-started/upgrading.md) |

## Administration

| Task | Guide |
| --- | --- |
| Run the terminal client and manage profiles | [SimpleX Chat](administration/simplex-chat.md) |
| Run an SMP message relay | [SMP server](administration/smp-server.md) |
| Run an XFTP file server | [XFTP server](administration/xftp-server.md) |
| Manage accounts, services, certificates, and logs | [Services](administration/services.md) |
| Configure listeners, storage, reports, proxies, and paths | [Configuration](administration/configuration.md) |
| Understand SQLite, SQLCipher, and PostgreSQL storage | [Storage](administration/storage.md) |
| Back up, restore, or migrate data | [Backup and restore](administration/backup-and-restore.md) |
| Diagnose service, database, client, and package failures | [Troubleshooting](administration/troubleshooting.md) |
| Review example configuration fragments | [SMP example](reference/smp-server.ini.example), [XFTP example](reference/file-server.ini.example), [login class example](reference/login.conf.example) |

## Building from source

| Task | Guide |
| --- | --- |
| Understand the build chain and host roles | [Build overview](building/overview.md) |
| Bootstrap GHC 9.10.3 and build the private toolchain | [Bootstrap](building/bootstrap.md), [Toolchain](building/toolchain.md) |
| Review native, Haskell, and test dependencies | [Dependencies](building/dependencies.md) |
| Inspect frozen source and toolchain manifests | [Source manifests](building/source-manifests.md) |
| Audit or regenerate OpenBSD patches | [Patches](building/patches.md) |
| Prepare caches and build without a network | [Offline builds](building/offline-builds.md) |
| Rebuild a historical distribution | [Reproducibility](building/reproducibility.md) |
| Create and inspect native packages | [Packaging](building/packaging.md) |

## Architecture

| Question | Guide |
| --- | --- |
| How do components, storage backends, and releases fit together? | [Architecture overview](architecture/overview.md) |
| Which programs, libraries, and actions exist? | [Components](architecture/components.md) |
| How is OpenBSD integration and haskell-openbsd reused? | [OpenBSD integration](architecture/openbsd-integration.md) |
| How does the GHC runtime cross fork and exec? | [GHC runtime](architecture/ghc-runtime.md) |
| How do SMP, XFTP, and the experimental worker separate roles? | [Privilege separation](architecture/privilege-separation.md) |
| How are IPC frames, descriptors, and workers handled? | [IPC](architecture/ipc.md) |

## Security

| Question | Guide |
| --- | --- |
| What are the security boundaries and validation status? | [Security overview](security/overview.md) |
| What threats and non-guarantees remain? | [Threat model](security/threat-model.md) |
| How do startup validation and confinement work? | [Sandboxing](security/sandboxing.md) |
| Which pledge promises are used where? | [Pledge](security/pledge.md) |
| Which paths are unveiled and how are overlaps rejected? | [Unveil](security/unveil.md) |
| What can each process access and what is verified? | [Privilege matrix](security/privilege-matrix.md) |
| How are inputs, builds, signatures, and releases protected? | [Supply chain](security/supply-chain.md) |
| Verify the package signing key | [Public key](simplex-openbsd-pkg.pub) |

## Development and maintenance

| Task | Guide |
| --- | --- |
| Contribute patches, documentation, or review evidence | [Contributing](development/contributing.md) |
| Run suites and interpret native validation | [Testing](development/testing.md) |
| Understand and inspect manual workflows | [Continuous integration](development/continuous-integration.md) |
| Refresh SimpleX Chat and SimpleXMQ snapshots | [Upstream updates](development/upstream-updates.md) |
| Follow versioning, signing, and release rules | [Release process](development/release-process.md) |
| Review historical release evidence | [Release evidence](development/release-evidence.md) |
| Check platform, ABI, and backend compatibility | [Compatibility](development/compatibility.md) |

## Reference

| Reference | Guide |
| --- | --- |
| Command and subcommand summary | [Commands](reference/commands.md) |
| Service, build, toolchain, and offline variables | [Environment variables](reference/environment-variables.md) |
| Configuration files and sections | [Configuration files](reference/configuration-files.md) |
| Installed, service, profile, and build paths | [Filesystem layout](reference/filesystem-layout.md) |
| Platform matrix and evidence status | [Supported platforms](reference/supported-platforms.md) |

## Manuals and releases

On an installed system, run `man 1 simplex-chat`, `man 1 smp-server`, or
`man 1 xftp-server`. The manual sources live in the repository `man/` directory. The
[change log](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/CHANGELOG.md) summarizes distribution changes and the
[security policy](https://github.com/daviduhden/simplex-chat-openbsd/security/policy)
describes private vulnerability reporting.
