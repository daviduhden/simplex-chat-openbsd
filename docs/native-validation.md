# Native validation on OpenBSD

Use this guide to assess a candidate, reproduce a failure or plan an
additional test. The [release evidence](audit.md) records completed
checks for a particular tag. The [suite inventory](test-inventory.md)
describes the coverage and exclusions of the current code.

## Select the right evidence

| Question | Where to look |
| --- | --- |
| Did the private compiler survive relocation? | Toolchain build, restore and validation logs for the same channel and CPU |
| Did the product build against the intended libraries? | `BUILDINFO`, `plans/*.json`, `*.ldd` and `*.version` under the runtime metadata directory |
| Which upstream examples ran? | Chat, MQ and openbsd suite logs and JSON counts |
| Was this exact package installed and exercised? | Lifecycle report, signed package name and SHA-256 |
| Did the selected architecture pass? | `validation-amd64.json` from the run and commit; `validation-arm64.json` only for a non-emulated native arm64 release |

The standalone [toolchain workflow](../.github/workflows/toolchain.yml)
can isolate compiler problems on amd64. A full
[native dispatch](release.md#build-and-validate) builds its own toolchains.
Do not substitute results from a different run. Package tests are
destructive. Use a disposable guest with no real accounts, databases,
service configuration or signing keys.

## Inspect workflow artifacts

For one target, download the matching package directory and suite
reports. Set `run` to the Actions run ID. Run these commands as an
ordinary user from a clean checkout with GitHub CLI access.

```sh
(
    set -eu
    : "${run:?Set the workflow run ID}"
    target=amd64-stable-sqlite
    gh run view "$run" --json headSha,conclusion,jobs
    gh run download "$run" --name "simplex-openbsd-$target" --dir "$run/package"
    gh run download "$run" --pattern "report-$target-*" --dir "$run/reports"
)
```

On OpenBSD, enter the new package directory and run
`sha256 -C` on each manifest before extracting archives. Verify the
[package signature](packaging.md#signed-packages) independently. Inspect
the reports before accepting an artifact. Signing can finish before the
upstream suites. A successful upload alone does not establish a pass.

Check that each `result.json` names the expected commit, run, kernel,
architecture, variant and suite. Inspect the original `native.log` for
unexpected skips, crashes or timeouts. JUnit represents a suite invocation
as a single case. Use the JSON and raw logs for example counts.
The [validator](../.github/ci/report.py) enforces minimum counts of 100
for each Hspec suite, 81 for openbsd (including the local IPC tests) and one
for the lifecycle. It
compares counts across channels within an architecture. Review changes
against previous baselines as well. A count above the minimum can still
hide a lost test.

## Reproduce a toolchain or linkage problem

Use a fresh host with matching base system and packages. As an
unprivileged builder, set `artifact` to the toolchain artifact
directory and `runtime` to the extracted runtime root.

```ksh
(
    set -eu
    : "${artifact:?Set artifact}" "${runtime:?Set runtime}"
    export TOOLCHAIN_PREFIX="$HOME/simplex-toolchain"
    sh scripts/restore-toolchain.sh "$artifact" "$TOOLCHAIN_PREFIX"
    SIMPLEX_BIN_DIR="$runtime/bin" sh scripts/run-native-tests.sh
)
```

The smoke script validates the compiler, checks each program's version,
help and dynamic linkage, and rejects an invalid XFTP worker descriptor.
Check these library boundaries separately with `ldd`.

| Package | Chat | SMP and XFTP |
| --- | --- | --- |
| SQLite | SQLCipher, no libpq | No libpq |
| PostgreSQL | libpq, no SQLCipher | libpq and the SQLCipher agent dependency |

Inspect the [toolchain prerequisites](toolchain.md), C ABI, shared
libraries and private package database if the loader fails. Verify
Template Haskell, hsc2hs, threaded RTS, FFI and linker behavior on the
target architecture. Never substitute an amd64 toolchain on arm64.

## Understand the package test

The [lifecycle harness](../scripts/test-packages.sh) needs root in a
fresh guest. It checks version ordering, installation, service ownership,
permissions and package removal. It creates a private routing domain
with loopback, initializes both relays and uses disposable Chat profiles.
The [client driver](../scripts/test-chat.pl) checks messages, persistence
and file contents across a restart, then repeats a file upload and
download while the experimental split XFTP worker owns the store. The
harness also exercises the worker protocol directly, rejects malformed
frames with a nonzero worker exit, checks exact parent/worker promise
sets and verifies both roles stop. See the [testing
guide](privsep-testing.md) and [privilege matrix](privilege-separation.md).

For PostgreSQL the package harness creates a socket-only cluster with
peer authentication. The upstream Hspec jobs create separate clusters
inside isolated routing domains. Their test roles can drop databases.
Never reuse production credentials or a shared database for either path.
See [database prerequisites](test-inventory.md#database-prerequisites).

## Additional acceptance checks

These checks extend the automated matrix. Record each result separately.
Do not infer success from the lifecycle summary.

- **Confinement.** Compare `ps -axww -o pid,ppid,uid,stat,pledge,rtable,comm`
  with the [privilege matrix](privilege-separation.md) before and after
  restart. Check positive and negative path access from the confined
  process. Process flags alone cannot establish the unveil allowlist.
  Test worker loss, inherited descriptors, late/malformed frames, symlink
  replacement, store ownership/mode, overlap rejection and resource
  exhaustion. Check for direct-access fallback or zombie processes.
  The lifecycle probe runs the split XFTP parent and direct worker with
  `+RTS -N2` and the default services with the single-capability default;
  compare additional capability counts where needed and verify orderly
  SIGINT/SIGTERM persistence for SMP.
- **Network and storage.** Exercise local IPv4 and IPv6, TLS certificate
  replacement, proxy forwarding, web assets, control ports and graceful
  shutdown. Test quota enforcement, expiration, interrupted transfers,
  full disks, log rotation and recovery after abrupt termination.
  Use a separate isolated network for multi-host tests.
- **Database recovery.** Use disposable copies of older schemas. Exercise
  migration, downgrade refusal, import and export where supported,
  concurrent writes, `pg_dump`, restore and rollback. Test SCRAM and TLS
  with dedicated certificates and explicit trust paths separately from
  local peer authentication. Check SQLCipher with a fresh key and a
  wrong-key negative case.
- **Resources.** Compare constrained and larger guests. Record CPU count,
  memory, login class, descriptor limits, RTS options, GC activity,
  resident memory and temporary storage. Distinguish application errors
  from host or workflow timeouts.

## Additional ARM hardware checks

After complete amd64 validation, an authorized native OpenBSD arm64 host
can provide hardware evidence beyond the hosted QEMU diagnostic runs.
Record the machine, kernel, package set, accelerator and host execution
method, and full distribution SHA. Follow the
[arm64 checklist](toolchain.md#native-acceptance-checks) for both
channels. Build and restore target-specific toolchains and repeat the
suite and package checks. QEMU or emulated arm64 reports are not
publishable. The current workflow has no native arm64 runner or provenance
path and its preflight rejects `publish=true` with `architectures=both`;
native arm64 publication requires implementing and reviewing those paths
before any arm64 package can publish.
