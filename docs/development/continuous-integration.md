# Continuous integration and manual workflows

The repository has two GitHub Actions workflows:

- [.github/workflows/toolchain.yml](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/workflows/toolchain.yml)
  builds, packages and validates the private OpenBSD GHC 9.14.2 and
  cabal-install 3.16.1.0 toolchain on amd64.
- [.github/workflows/native-release.yml](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/workflows/native-release.yml)
  builds candidate packages, validates native suites, signs candidates
  and can publish an amd64 release after the complete matrix passes.

Both workflows are manual-only. Their sole trigger is
`workflow_dispatch`; there are no `push`, `pull_request`, schedule or
`workflow_run` triggers. Every dispatch requires authorization and should
start from a reviewed `main` commit. See the
[release process](release-process.md) for publication requirements and
[testing](testing.md) for suite and evidence rules.

## Workflow summary

| Workflow | Jobs | Release effect |
| --- | --- | --- |
| `toolchain.yml` | static, guest-export, build-toolchain, validate-toolchain | None. Artifacts are retained for inspection and reuse diagnostics. |
| `native-release.yml` | preflight, amd64 toolchain, build, sign, signed lifecycle, upstream suites, amd64 validation, optional arm64 chain, publish | Can publish only a signed full amd64 matrix on `main`. |

## Dispatch inputs

`toolchain.yml` has no inputs. It validates `main`, builds the toolchain
on stable and current amd64, then restores and validates each packaged
archive in a fresh guest.

`native-release.yml` accepts these inputs:

| Input | Type | Default | Meaning |
| --- | --- | --- | --- |
| `channel` | choice: `both`, `stable`, `current` | `both` | OpenBSD channel matrix |
| `backend` | choice: `both`, `sqlite`, `postgresql` | `both` | Storage backend matrix |
| `architectures` | choice: `amd64`, `both` | `amd64` | `both` adds hosted QEMU arm64 diagnostic jobs after amd64 validation; it is not publishable |
| `diagnostic_toolchain` | string | empty | Previous completed native run ID whose amd64 toolchain is reused for diagnostics only |
| `rebuild` | boolean | `false` | Allow a new publication revision when build inputs match the previous release |
| `publish` | boolean | `false` | Publish verified signed packages for the frozen UTC date from `main` |

### Input interactions

- A fresh toolchain (`diagnostic_toolchain` empty) runs the selected
  amd64 build matrix, candidate validation, signing on `main`, signed
  package lifecycle tests and upstream suites. Even with `publish=false`,
  a partial matrix or `architectures=both`, an authorized main dispatch
  with an empty diagnostic field signs amd64 candidates. With
  `architectures=both` it also signs emulated arm64 candidates.
  Confirmation of signing authorization is required before dispatch.
- A diagnostic run (`diagnostic_toolchain` nonempty) skips toolchain
  building and signing. It still builds selected targets, packages a
  native candidate, uploads diagnostic-only archives, runs an unsigned
  lifecycle probe and runs the selected upstream suites with the reused
  compiler for diagnosis. It cannot publish or provide release evidence.
- A partial `channel` or `backend` selection runs only the selected amd64
  build, sign, lifecycle and upstream targets. The full amd64 validation
  job is skipped, so publication is impossible; the preflight also
  rejects `publish=true` in this mode.
- `architectures=both` runs the complete amd64 gate first. Only after
  `validate-amd64` succeeds does it start arm64 toolchain, build, sign,
  lifecycle, upstream and validation jobs for the selected channels and
  backends. Hosted arm64 runs OpenBSD under QEMU on x86_64. Their reports
  are diagnostic only. Preflight rejects `publish=true` whenever
  `architectures` is not `amd64`, and the release validator rejects
  emulated arm64 reports.
- `publish=true` requires `main`, a fresh toolchain, `channel=both`,
  `backend=both` and `architectures=amd64`. The preflight checks the UTC
  publication date and package version format before any build starts;
  tag uniqueness and unused revisions are checked again at publication.
  The publish job also requires a successful `validate-amd64` result.
- `rebuild=true` only affects the publish job's comparison with the
  previous dated release. It does not skip building, testing, signing or
  validation. Use it only for an intentional new revision of otherwise
  unchanged build inputs.

## Job graph and matrices

### `native-release.yml`

| Job | Needs | Matrix or condition | Purpose |
| --- | --- | --- | --- |
| `preflight` | none | ubuntu-latest | Static checks, input replay, report tests, main check and publication constraints |
| `prepare-toolchain` | `preflight` | selected channels, amd64 | Builds and packages the private toolchain; action step is skipped when a diagnostic toolchain is reused |
| `build` | `prepare-toolchain` | selected channels and backends, amd64 | Boots a fresh guest, verifies diagnostic toolchain origin if used, restores compiler, builds and packages one candidate |
| `sign` | `build` | selected channels and backends, amd64; fresh toolchain and `main` | Validates unsigned candidate, embeds signify signature and uploads signed artifact under `package-signing` |
| `test-signed` | `sign` | selected channels and backends, amd64 | Boots a fresh guest, verifies and installs the signed package, runs lifecycle and uploads report |
| `upstream` | `prepare-toolchain` | `openbsd`, `chat`, `mq` suites for selected channels and backends, amd64 | Runs one upstream suite in its own fresh guest with the fresh or verified diagnostic toolchain and uploads report |
| `validate-amd64` | `prepare-toolchain`, `build`, `sign`, `test-signed`, `upstream` | Successful full amd64 matrix with fresh toolchain | Requires 16 complete reports and uploads `validation-amd64.json` |
| `prepare-toolchain-arm64` | `validate-amd64` | `architectures == both` | Builds or skips arm64 toolchain jobs |
| `build-arm64` | `prepare-toolchain-arm64` | `architectures == both` | Builds emulated arm64 candidates |
| `sign-arm64` | `build-arm64` | `architectures == both`, fresh toolchain and `main` | Emulated arm64 candidate signing under `package-signing` |
| `test-signed-arm64` | `sign-arm64` | `architectures == both` | Emulated arm64 signed lifecycle report |
| `upstream-arm64` | `prepare-toolchain-arm64` | `architectures == both`, fresh toolchain | Emulated arm64 upstream suite reports |
| `validate-arm64` | the five arm64 jobs | Successful full arm64 selection with fresh toolchain | Requires 16 arm64 reports and uploads `validation-arm64.json`; platform is marked QEMU emulation |
| `publish` | `validate-amd64`, `validate-arm64` | `publish=true`, fresh toolchain, `main`, successful architecture validation | Verifies signed packages and validation summaries, creates tag/draft, checks downloads and publishes |

### `toolchain.yml`

| Job | Needs | Matrix | Purpose |
| --- | --- | --- | --- |
| `static` | none | ubuntu-latest | Requires `main`, installs the static linters and runs `STRICT_TOOLS=1 sh scripts/check-static.sh` |
| `guest-export` | `static` | stable amd64 | Checks a clean builder account, dropped privileges, binary transfers and output ownership in a disposable guest. No signing or uploads. |
| `build-toolchain` | `static` | stable, current amd64 | Boots a fresh guest, upgrades channel, builds and packages toolchain |
| `validate-toolchain` | `build-toolchain` | stable, current amd64 | Restores archive under a different prefix in a fresh guest and runs strict toolchain validation |

## Preflight checks

The native-release preflight runs on `ubuntu-latest` with a 45-minute
timeout and read-only repository permissions. It performs:

1. Pinned checkout of the dispatched SHA with credentials not persisted.
2. Installs `ksh`, `mandoc`, `shellcheck` and pinned `actionlint`, then
   runs `STRICT_TOOLS=1 sh scripts/check-static.sh` for repository static
   validation and script regression tests.
3. Installs `dos2unix`, runs `sh scripts/preflight.sh` to replay source
   preparation for both profiles and backends, checks test targets and
   the index state, and prepares toolchain inputs; then runs
   `python3 -B .github/ci/test_report.py`.
4. Requires `GITHUB_REF` to equal `refs/heads/main`.
5. For publication, rejects a nonempty `diagnostic_toolchain`, rejects
   selections other than `channel=both` and `backend=both`, rejects
   `architectures` other than `amd64`, and runs
   `perl scripts/publish.pl --check-tag` to check the current UTC date and
   package version format; unused tags and revisions are checked later by
   the publish job.

The toolchain workflow's static job similarly requires `main`, installs the
same static linters and runs strict static validation.

## Permissions, environments and secrets

`native-release.yml` sets `permissions: contents: read` at workflow
level. Jobs that need more request it explicitly.

| Job | Permissions | Environment | Notes |
| --- | --- | --- | --- |
| `preflight`, `prepare-toolchain`, `validate-amd64`, `prepare-toolchain-arm64`, `validate-arm64`, `test-signed` | `contents: read` inherited | None | Read-only repository access |
| `build`, `build-arm64`, `upstream` | `contents: read`, `actions: read` | None | Reads prior workflow run/artifact for diagnostic toolchain reuse |
| `sign`, `sign-arm64` | `contents: read` inherited | `package-signing` | Receives `SIGNIFY_PACKAGE_KEY` only in the signing step; restricted to reviewed `main` runs |
| `test-signed-arm64`, `upstream-arm64` | `contents: read` inherited | None | Emulated arm64 diagnostic evidence |
| `publish` | `actions: read`, `contents: write` | None | Only job with write access; downloads artifacts and publishes release |

`toolchain.yml` sets read-only repository permissions for every job and
has no environment or secret. The `package-signing` environment should be
restricted to the `main` branch. Both `sign` and `sign-arm64` use the
signing secret whenever their conditions are met, including when
`publish=false`; the publish job does not receive the signing key. See
the [release process](release-process.md) for key custody and rotation.

## Pinned actions, concurrency and checkout controls

External actions are pinned to full commit SHAs with release comments:

| Action | Pinned version | Used for |
| --- | --- | --- |
| `actions/checkout` | `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1) | Repository checkout |
| `vmactions/openbsd-vm` | `e134fcc94e49365caeaf8934e490b79381d4b1b4` (v1.5.0) | OpenBSD guest boot with QEMU/x86 or emulated arm64 |
| `actions/download-artifact` | `9000827ccba6bdab643e8b6fd33ac0654aef8333` (v8.0.2) | Toolchain, candidate, signed package and report downloads |
| `actions/upload-artifact` | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` (v7.0.2) | Toolchain, diagnostic, candidate, signed package and report uploads |

Checkout steps set `persist-credentials: false` and `ref: ${{ github.sha }}`.
Build, upstream test and publish jobs use `fetch-depth: 0` for ancestry,
input diff and tag history checks. Dependabot covers GitHub Actions in `/` and
`/.github/actions/*`, runs weekly on Monday at 06:00 UTC, allows at most
five open pull requests and groups minor and patch updates. Review each
suggested action update and its pinned commit before integration.

Concurrency groups are scoped by ref and never cancel active work:

- `toolchain.yml`: `simplex-openbsd-toolchain-${{ github.ref }}`
- `native-release.yml`: `simplex-openbsd-${{ github.ref }}`

Both use `cancel-in-progress: false` so a publication or build is not
canceled by a later dispatch. Runs from the same ref serialize; runs on
other refs are still rejected by `main` checks.

## Guest scripts

The workflows run guest operations through the host-side adapter
[scripts/run-in-guest.pl](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/run-in-guest.pl), which accepts
only validated stages and writes a temporary script under `RUNNER_TEMP`:

| Stage | Guest script | Behavior |
| --- | --- | --- |
| `upgrade` | `scripts/upgrade-vm.ksh` | Runs `syspatch` on stable or `sysupgrade -s -n` on current with up to three attempts for transient mirror failures, records boot time and schedules a delayed reboot |
| `check` | `scripts/check-vm.ksh` | Performs one boot-time and kernel check against the requested channel and stable release from `sources/versions.tsv`; `run-in-guest.pl` repeats the check until it succeeds or times out |
| `build` | `scripts/build-vm.ksh` | Installs packages, creates unprivileged `simplexbuild` account with `pbuild` limits, restores/validates the private toolchain, runs `scripts/build.pl` with `BUILD_JOBS=1`, and flattens output artifacts |
| `toolchain-build` | `scripts/toolchain-vm.ksh build` | Installs bootstrap tools, prepares, builds, validates and packages the private toolchain |
| `toolchain-validate` | `scripts/toolchain-vm.ksh validate` | Restores the packaged archive under a different prefix, drops any archived validation marker, and validates the restored tree |

`scripts/package-vm.ksh` runs `scripts/package-openbsd.sh` as the
unprivileged builder to create the native package. `scripts/test-packages.sh`
and `scripts/test-upstream.ksh` run inside disposable guests through the
report recorder; see [testing](testing.md#native-entry-points).

OpenBSD guests are booted with release `8.0`, `arch: x86_64` on amd64 or
`aarch64` on arm64, `sync: scp`, `cpu: 3`, `mem: 8192` and
`disable-cache: true`. Arm64 uses QEMU emulation on an x86_64 host. On
amd64, every job prepends the wrapper from `scripts/setup-qemu-pin.sh`
before booting the guest. The wrapper runs `scripts/qemu-cpu-pin.py`,
which pins each QEMU vCPU thread to a fixed runner CPU and the remaining
QEMU threads to the last allowed CPU. This prevents intermittent
`KVM_EXIT_FAIL_ENTRY` (`hardware error 0x7`) guest freezes observed on
AWS-hosted nested-KVM Ubuntu 24.04 runners with Intel Xeon 6975P-C hosts
when vCPU threads migrate between host CPUs. Emulated arm64 jobs keep the
unwrapped QEMU binary.

## Diagnostic toolchain reuse

Setting `diagnostic_toolchain` to a previous numeric run ID skips
toolchain build and signing for faster failure analysis. The build and
upstream jobs verify all of the following before downloading or using
that artifact:

- the input is a positive decimal run ID;
- the prior workflow run is a completed `workflow_dispatch` of
  `.github/workflows/native-release.yml` from `main`; a later test
  failure does not invalidate a successfully built toolchain for
  diagnostic reuse;
- the prior head SHA is a full 40-hex commit and an ancestor of the
  dispatched commit;
- the selected channel is `stable` or `current`;
- the job named `amd64 Build private toolchain on OpenBSD <channel>`
  succeeded with the step `Build and package private toolchain in OpenBSD`;
- the unexpired artifact `toolchain-openbsd-<channel>-amd64` exists;
- the compiler inputs have not changed since the prior SHA:
  `.github/actions/build-toolchain`, `patches/ghc`,
  `patches/cabal-install`, `scripts/*toolchain*`, `scripts/check-vm.ksh`,
  `scripts/upgrade-vm.ksh`, `scripts/run-in-guest.pl`,
  `scripts/PatchResult.pm`, `scripts/build-ghc.sh`,
  `scripts/build-cabal.sh`, `sources/ghc.tsv`,
  `sources/cabal-install*`, `sources/toolchain.tsv`,
  `sources/bootstrap.tsv`; and
- `sources/versions.tsv` is unchanged except for the `package` and
  `source-date-epoch` lines, neither of which the compiler consumes.

The build downloads that toolchain artifact and runs it in a fresh guest.
The package lifecycle runs in `--diagnostic` mode without signature
verification, and the selected upstream suites run with the same
verified compiler. Diagnostic builds cannot publish, and the preflight
rejects `publish=true` with a nonempty diagnostic field. Diagnostic
artifacts and reports are retained for investigation only and are never
release evidence. Validation removes stale `validated.info` markers
before revalidation; restored archives also drop any archived marker
until a fresh validation succeeds.

Candidate, signed package, diagnostic, report and validation uploads set
`overwrite: true`, so an operator can rerun a failed guest job and its
dependent jobs in the same workflow run without artifact name conflicts.
Successful jobs and their artifacts from the previous attempt remain
available to the rerun.

## Report aggregation

Each native job runs `python3 .github/ci/report.py` with `ARCH`,
`CHANNEL`, `BACKEND` and `SUITE`. The recorder wraps the guest command,
captures `native.log`, writes `result.json` and one-case `junit.xml`, and
appends JSON to the step summary. It validates the suite identity,
kernel channel, sandbox label, minimum counts and zero failures, pending,
skipped, missing or nonzero exit. Minimums are 100 Chat examples, 100 MQ
examples, 81 openbsd cases and one lifecycle result. Lifecycle records
the exact package filename and SHA-256.

The aggregation job runs `python3 .github/ci/report.py amd64` or `arm64`.
It verifies all 16 report directories for the architecture, compares log
counts with JSON counts, checks JUnit structure, requires matching counts
across channels for each backend and suite, and writes
`validation-<arch>.json`. For arm64 the platform is recorded as
`QEMU emulation`; `publish.pl` rejects such reports. See
[testing](testing.md#workflow-artifacts-and-reports) for manual artifact
inspection and report validation details.

## Artifacts and retention

| Artifact | Producer | Contents | Retention |
| --- | --- | --- | --- |
| `toolchain-openbsd-<channel>-<arch>` | toolchain action / prepare jobs | Packaged toolchain archive and `.sha256` manifest from `out/` | Default repository retention |
| `candidate-<arch>-<channel>-<backend>` | fresh amd64/arm64 build | Unsigned candidate package, runtime/source archives and checksum files from `out/` | 1 day; never distribute |
| `diagnostic-only-<channel>-<backend>` | diagnostic build | Runtime/source archives and backend checksum from `out/` | 2 days |
| `simplex-openbsd-<arch>-<channel>-<backend>` | `sign` or `sign-arm64` | Signed native package, package digest, variant checksum and archives | Default repository retention |
| `report-<arch>-<channel>-<backend>-<suite>` | lifecycle and upstream jobs | `native.log`, `result.json`, `junit.xml`; uploaded even on failure | Default repository retention |
| `validation-amd64` | `validate-amd64` | `validation-amd64.json` with 16 suite rows | Default repository retention |
| `validation-arm64` | `validate-arm64` | `validation-arm64.json` with QEMU emulation platform rows | Default repository retention |

Signed artifacts are not release evidence until the validation jobs pass
and the publish job verifies the complete set. Candidate artifacts expire
quickly and must not be distributed.

## Publication behavior

The publish job runs only after successful architecture validation on
`main` with publication enabled. It checks out the dispatched commit with
full history, installs `signify-openbsd`, downloads signed packages into
`out/` and validation artifacts into `validation/`, then runs
`scripts/publish.pl` with the selected `DIST_*` environment. The script
validates archive contents and allowlists, checksums, metadata, commit
pins, plans, linkage, signatures and validation reports before creating
the annotated tag and draft release, downloading all draft assets and
publishing. Current behavior requires the full amd64 matrix
(`channel=both`, `backend=both`, `architectures=amd64`) with a fresh
toolchain; `architectures=both` can build and sign emulated arm64
diagnostic artifacts but cannot publish. See the
[release process](release-process.md) for tag, draft and signing-key
rules.

## Inspecting runs

Use GitHub CLI from a clean checkout with access to the repository:

```sh
gh run list --workflow native-release.yml --limit 5
gh run list --workflow toolchain.yml --limit 5
gh run view RUN_ID --json headSha,conclusion,jobs
gh run watch RUN_ID --exit-status
gh run view RUN_ID --log-failed
gh run download RUN_ID --pattern 'report-*' --dir out
```

Replace `RUN_ID` with the numeric run ID from the run URL. Inspect the
job log, `native.log`, `result.json`, `junit.xml` and
`validation-amd64.json` before accepting any result. Treat job timeouts,
canceled runs, missing artifacts, pending or skipped mandatory cases and
incomplete matrices as blockers; never combine partial runs.
