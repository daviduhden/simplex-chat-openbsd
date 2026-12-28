# Privilege separation overview

The server packages use OpenBSD primitives through the pinned
[haskell-openbsd](haskell-openbsd.md) component and a small native IPC
layer. This page links the design, policy, runtime and test details.

| Topic | Guide |
| --- | --- |
| Implemented process and privilege matrix | [Privilege separation](privilege-separation.md) |
| Process boundaries and lifecycle | [Privilege-separation architecture](privsep-architecture.md) |
| Native frame and spawn protocol | [IPC and descriptor passing](privsep-ipc.md) |
| Pledge, unveil and path policy | [OpenBSD sandbox policy](sandbox.md) |
| GHC runtime and fork/exec rules | [GHC runtime boundary](ghc-runtime.md) |
| Reused upstream component and patches | [haskell-openbsd component](haskell-openbsd.md) |
| Unit, static and native tests | [Privilege-separation testing](privsep-testing.md) |

SMP and direct XFTP run as unprivileged service accounts with a
fail-closed pledge and unveil policy. The experimental `SIMPLEX_PRIVSEP=1`
XFTP mode adds a second process that owns only the file store. Chat keeps
a single unprivileged interactive process because its terminal, profile,
attachment, archive and relay-selection paths change at runtime. Both
server storage variants (SQLite/SQLCipher metadata and PostgreSQL
metadata) retain the same separation rules.
