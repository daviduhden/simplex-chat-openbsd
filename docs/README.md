# Documentation

Start with the guide for the task at hand. Paths to source code,
workflow definitions and contribution policies refer to the matching
repository checkout. Installed guides live in `/usr/local/share/simplex/docs`.

The first release (2026-12-27) predates this index, the build overview
and the three component guides. Read those guides here and use the
installed manuals to check the options in that release.

## Install and use Chat

| Task | Guide |
| --- | --- |
| Check release coverage and select a package | [Platform table](../README.md#supported-platforms) |
| Verify downloads, install, upgrade or remove a package | [Package installation](packaging.md) |
| Start Chat, select a profile and connect to relays | [SimpleX Chat](simplex-chat.md) |
| Look up a command | [simplex-chat(1)](../man/simplex-chat.1), [smp-server(1)](../man/smp-server.1), [xftp-server(1)](../man/xftp-server.1) |

On an installed system, run `man 1 simplex-chat`, `man 1 smp-server`
or `man 1 xftp-server` for the manual shipped with that binary.

## Operate services

Begin with [accounts and directory ownership](services.md#service-accounts).
Then follow the [SMP relay](smp-server.md) or [XFTP file server](xftp-server.md)
guide. The [SMP](smp-server.ini.example) and [XFTP](file-server.ini.example)
examples are fragments to merge into generated configurations.

- [PostgreSQL storage](services.md#postgresql-storage)
- [Backups and recovery](services.md#backups-and-recovery)
- [Troubleshooting](services.md#troubleshooting)

## Understand and audit the system

| Question | Reference |
| --- | --- |
| Which components and stores interact? | [Architecture](architecture.md) |
| What does each process need to access? | [Privilege matrix and IPC](privilege-separation.md) |
| What can a package signature or a sandbox protect? | [Security boundaries](security.md) |
| Which checks ran on released binaries? | [Audit evidence](audit.md) |

## Build and maintain

1. [Build from source](building.md). Review the [bootstrap inputs](bootstrap.md)
   and [private toolchain](toolchain.md) before choosing a build host.
2. Check the [Chat](chat-update.md) and [MQ](mq-update.md) snapshots,
   [OpenBSD patches](openbsd-patches.md) and [offline replay](reproducibility.md).
3. Review the [test inventory](test-inventory.md) and
   [native validation guide](native-validation.md).
4. Follow the [release process](release.md) for signing, validation gates
   and publication. See [Contributing](../CONTRIBUTING.md) for review criteria.
