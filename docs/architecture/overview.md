# Architecture overview

This project builds the SimpleX Chat terminal client, the SMP message
relay and the XFTP file server as native OpenBSD packages outside the
Ports tree. One package covers one OpenBSD channel, architecture and
storage variant; all three programs travel together. See the
[documentation index](../README.md) and
[runtime components](components.md) for the installed layout.

## Runtime shape

Chat connects to one or more configured SMP relays and XFTP servers.
Operators can run SMP and XFTP on different machines, and installing Chat
does not require either service. Both server start paths apply a
fail-closed pledge and unveil policy. The optional XFTP file-store worker
remains an experimental, opt-in descriptor-passing split; see
[privilege separation](privilege-separation.md) and
[OpenBSD sandboxing](../security/sandboxing.md).

```mermaid
flowchart LR
    C["simplex-chat"] -->|messages and file descriptions| S["smp-server"]
    C -->|file chunks| X["xftp-server"]
    C --> D["Profile and agent stores"]
    S --> M["Memory and store-log storage"]
    S -.->|optional| P["PostgreSQL"]
    X --> F["File metadata"]
    X -->|default direct access| R["File-store root"]
    X -.->|experimental SIMPLEX_PRIVSEP=1| W["xftp-server file worker"]
    W -->|opens and returns descriptors| R
    F -.->|optional| P
```

## What identifies a build?

| Question | Authoritative input |
| --- | --- |
| Which upstream code? | Full commits and archive SHA-256 digests in `sources/chat.tsv` and `sources/mq.tsv`, plus the pinned `haskell-openbsd` component commit and digest. Each refresh resolves both official `master` branches once; the OpenBSD binding pin is reviewed separately. |
| Which version does each program report? | The upstream Cabal version. The current frozen snapshot records SimpleX Chat 7.2.0.1 and SimpleXMQ 7.2.2.0; the historical 2026-12-27 release predates it. See the [upstream update guide](../development/upstream-updates.md). |
| Which OpenBSD distribution? | An annotated UTC date tag on the tested `main` commit. The first tag `YYYY-MM-DD` maps to `YYYYMMDD`; revision `.1` maps to `p1`. |
| Which inputs can change between builds? | The OpenBSD kernel, system packages and available build infrastructure. Compare `BUILDINFO`, library reports, plans and test kernels, especially on current. |

The source timestamp in `sources/versions.tsv` normalizes archive times.
It can differ from a publication date. Hackage resolution uses the dated
`index-state` in `sources/common.project`; build metadata records it with
the resolved plans. To reconstruct a release, start with its tag and its
inputs. Refreshing `master` selects a new snapshot. See
[reproducibility](../building/reproducibility.md) for cache requirements
and limits.

## From checkout to release

The manual `native-release.yml` workflow runs the following sequence.
A signing job can finish while upstream tests are still running;
publication waits for the selected validation path.

```mermaid
flowchart TD
    A["Dispatched main commit"] --> B["Preflight: static checks, exact patch replay, main and publication rules"]
    B --> C["Private toolchain per selected OpenBSD channel"]
    C --> D["Build Chat and MQ in isolated projects"]
    C --> G["Run openbsd, Chat and MQ suites in separate guests"]
    D --> E["Sign amd64 candidate on a separate runner"]
    E --> F["Install and test signed package in a fresh guest"]
    F --> H["Validate 16 amd64 reports"]
    G --> H
    H --> I{"architectures=both?"}
    I -->|"no"| J{"Publish enabled?"}
    I -->|"yes"| K["QEMU arm64 toolchain, build, signing and diagnostics"]
    K --> L["validation-arm64.json is diagnostic only"]
    L --> M["Publication blocked by preflight; native arm64 publication is an unimplemented future path"]
    J -->|"no"| N["Retain candidate artifacts; no release"]
    J -->|"yes: full amd64 matrix"| O["Verify report set, packages and digests"]
    O --> P["Create annotated tag, verify draft downloads and publish"]
    B -.->|"publish=true with architectures=both or a partial matrix"| Q["Dispatch rejected before build"]
```

A full amd64 run covers 8.0-stable and current, each with SQLite and
PostgreSQL, and publishes four packages plus one consolidated
`validation-amd64.json` summary covering 16 suite invocations (four
suites across two channels and two backends). A release does not wait
for arm64 when native arm64 infrastructure is unavailable. The optional
arm64 jobs run OpenBSD under QEMU CPU emulation on x86_64 after the
complete amd64 matrix passes. Their reports are diagnostic only:
emulated arm64 output cannot satisfy publication. The current workflow
has no native arm64 runner or provenance path, and preflight rejects
`publish=true` with `architectures=both`; implementing and reviewing
that path is required before any arm64 package can publish.

Partial channel or backend dispatches run only the selected amd64 targets
and cannot publish. A run using a previous diagnostic toolchain bypasses
signing and upstream suites and cannot publish. The separate manual
`toolchain.yml` workflow exercises the compiler independently. See the
[release runbook](../development/release-process.md), the
[continuous integration guide](../development/continuous-integration.md)
and the [release evidence](../development/release-evidence.md) for
historical results. The [security overview](../security/overview.md)
explains what these gates and signatures can establish.
