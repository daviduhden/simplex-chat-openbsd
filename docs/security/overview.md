# Security overview

This section describes the security model, trust boundaries, sandbox
policy and evidence limits for the distribution. For operator tasks,
start with [installation](../getting-started/installation.md) and
[service administration](../administration/services.md). Report
suspected vulnerabilities privately through the
[security policy](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/SECURITY.md).

The [threat model](threat-model.md),
[supply-chain guide](supply-chain.md),
[sandboxing guide](sandboxing.md), [pledge policy](pledge.md),
[unveil policy](unveil.md) and
[privilege matrix](privilege-matrix.md) expand the summaries below.

## Security model

The distribution trusts the reviewed repository commit, the upstream
inputs selected by the maintainers, the build infrastructure, the OpenBSD
base system, official package repositories and the signing environment.
A compromised trusted input can produce a harmful package with
internally consistent metadata. The controls reduce ordinary mistakes
and narrow runtime authority; they do not make the release chain
trustless.

`simplex-chat` and administrative commands run with the caller's
account and privileges. `smp-server` and `xftp-server` run under
dedicated unprivileged service accounts and apply fail-closed `pledge(2)`
and `unveil(2)` rules during `start`. Configuration and credential files
are unveiled individually, writable rules may not overlap read-only
paths, and set-ID execution is rejected before directory creation or
sandboxing. The optional XFTP file-store worker is experimental,
opt-in through `SIMPLEX_PRIVSEP=1`, shares the service UID and fails
closed with no direct-access fallback.

```mermaid
flowchart LR
    SRC["Reviewed main commit, pins and patches"] --> BUILD["Disposable OpenBSD guest build"]
    BASE["OpenBSD base and official packages"] --> BUILD
    TOOL["Private GHC and cabal-install toolchain"] --> BUILD
    BUILD --> CAND["Unsigned candidate and build metadata"]
    CAND --> SIGN["Separate signing runner with package-signing"]
    SIGN --> PKG["Signed native package"]
    PKG --> TEST["Fresh-guest signed package lifecycle"]
    TOOL --> SUITES["Isolated upstream suites"]
    TEST --> VALID["Validation summary for architecture"]
    SUITES --> VALID
    VALID --> PUB["Publication job"]
    PUB --> DL["Operator verifies key, checksums and signature"]
    KEY["Independently authenticated public key"] --> DL
    DL --> HOST["OpenBSD host and package trust"]
    HOST --> SVC["Pledged and unveiled service"]
    SVC --> DATA["State, private keys and file store"]
```

## Status vocabulary

The architecture and security guides use these labels:

| Status | Meaning |
| --- | --- |
| `implemented` | The code path exists in the reviewed checkout and matches the documented design. It is not by itself runtime proof. |
| `static-only` | Established by source review, manifest checks or patch replay, without a native runtime result. |
| `native-test-present` | A test or harness in the current tree exercises the behavior, but its result must be tied to the exact commit under review. |
| `current-commit-required` | No accepted native report exists for the current commit. Earlier releases, partial matrices, diagnostic toolchains and QEMU arm64 runs do not count. |
| `experimental` | An opt-in, fail-closed path that is not production-ready pending complete current native validation; this describes the XFTP split worker. |

## Explicit non-guarantees

- A package signature authenticates the package bytes and the signing
  key holder. It does not prove the absence of vulnerabilities, release
  freshness or compatibility. Installing the key grants system-wide
  package trust.
- Source digests and pins authenticate bytes against the chosen
  manifests. Review manifest and upstream changes together; independent
  byte-for-byte rebuild reproducibility is not established.
- `pledge(2)` and `unveil(2)` restrict future operations and pathnames.
  They do not revoke descriptors opened earlier, reserve CPU, memory,
  disk or descriptors, or create a separate identity for the XFTP split
  parent and worker.
- Chat and administrative commands run outside the serving sandbox with
  caller privileges. Administrative certificate commands can read the
  CA private key when it is restored temporarily.
- Static checks, historical release evidence and previous binaries do not
  validate the current commit. Current-commit native evidence is
  required for the full amd64 matrix.
- QEMU-emulated arm64 reports are diagnostic only and never publishable.
  Preflight rejects `publish=true` with `architectures=both`; native
  arm64 publication awaits an authorized non-emulated host plus runner
  and provenance support.
- Manual W^X, PIE, ASLR, LibreSSL and TLS checks are not validated by the
  automated suite; record manual evidence separately. The
  [threat model](threat-model.md) lists these limits.

Incident response steps are in the
[supply-chain guide](supply-chain.md#incident-response).
