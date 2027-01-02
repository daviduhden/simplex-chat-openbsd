---
name: simplex-validation
description: Check static invariants, review test coverage or diagnose a manual Actions failure.
---

# Validation

Locate the first failing boundary. Obtain the exact revision, workflow
inputs, permitted checks and platform matrix before drawing conclusions.

## Objective

Run the permitted static checks, review test coverage and suite
integrity, or diagnose a manual Actions failure without compiling
locally, weakening coverage or claiming unverified native results.

## When to use

Use for static validation, manifest or patch check failures, test
coverage review, report or artifact inspection, diagnosing a manual
GitHub Actions run, or verifying validation gates before release.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the testing, GitHub Actions and release policies.
- Read the [testing](../../../docs/development/testing.md),
  [continuous integration](../../../docs/development/continuous-integration.md),
  [release evidence](../../../docs/development/release-evidence.md),
  [compatibility](../../../docs/development/compatibility.md) and
  [security overview](../../../docs/security/overview.md) guides.
- Obtain the exact revision, workflow inputs and run ID for any Actions
  diagnosis. Confirm which checks and any workflow actions the current
  request authorizes.
- Never compile or run guests locally. Never print secrets or private
  data from logs.

## Relevant files

- `scripts/check-docs.pl`, `scripts/check-manifests.pl`,
  `scripts/check-static.sh`, `scripts/preflight.sh`,
  `scripts/test-upstream.ksh`, `scripts/test-packages.sh`,
  `scripts/run-native-tests.sh`, `tests/run-tests.pl`.
- `.github/ci/report.py`, `.github/ci/test_report.py`,
  `.github/workflows/native-release.yml`,
  `.github/workflows/toolchain.yml`,
  `.github/actions/build-toolchain/action.yml`.
- [Testing guide](../../../docs/development/testing.md),
  [patches](../../../docs/building/patches.md) and
  [offline builds](../../../docs/building/offline-builds.md).

## Procedure

1. For documentation-only scope run `perl scripts/check-docs.pl`.
   Where script tests are allowed, run
   `STRICT_TOOLS=1 sh scripts/check-static.sh`. Check Perl, sh and ksh
   syntax, ShellCheck, actionlint, mandoc, manifests and script tests.
   Run clean offline patch replay separately with
   `scripts/prepare-sources.pl` or `scripts/prepare-toolchain.pl`. Never
   compile or run guests locally.
   Retain the offline work-directory cases in `tests/run-tests.pl` for
   private creation and reuse, ownership restrictions, linked paths and
   writable parents.
   Check guest export plans for single and multiple backends, toolchains
   and native packages. Cover regular files and linked input rejection.
   Use the `guest-export` job in `toolchain.yml` for the separate OpenBSD
   identity and file transfer fixture in `tests/guest-export.pl`. It needs
   a fresh account in a disposable guest and must never run locally.
2. Read the testing guide, privilege matrix,
   `scripts/test-upstream.ksh`, `.github/ci/report.py` and
   `.github/workflows/native-release.yml`. Check the run SHA and job
   conclusions with `gh run view`. Inspect full logs as well as
   `--log-failed` and the original suite artifacts. Verify the openbsd
   minimum includes the IPC tests and that the lifecycle probe covers
   split-worker upload/download, malformed/truncated protocol failure,
   clean EOF, orderly SIGTERM reaping and `-N2` RTS runs. Do not disclose
   keys, private messages or connection strings.
3. Preserve all applicable tests. Fix the earliest cause and look for
   equivalent failures. Add a regression check. Dispatch only with
   applicable authorization, on the corrected `main` SHA. Never treat
   diagnostic compiler reuse as release evidence. With an empty
   `diagnostic_toolchain`, even a partial `publish=false` run requests
   signing. Verify that authorization covers signing before dispatch.

## Restrictions

- Never compile, boot VMs, enter guests or run native suites or
  destructive lifecycle tests locally. Only authorized OpenBSD hosts or
  manual workflows with current authority may produce native evidence.
- Do not trigger, cancel, rerun, approve, publish, tag, push or commit
  without explicit current authorization. Current authorization for
  static review grants no workflow or signing authority.
- Never use filtered diagnostics, partial runs or reused compilers as
  release evidence. Never drop coverage, accept unexpected skips or
  filter tests to make a suite pass.
- Use parallel subagents for independent diagnosis with disjoint
  ownership and independent review for test, workflow or release-gate
  changes. Keep secrets and live data out of logs and reports.

## Checks

- Run the applicable commands in `agents/static-analysis.md`.
- Verify suite counts, discovery, timing, kernel, sandbox description,
  report identity and matrix completeness with `.github/ci/report.py`
  and the uploaded JSON, JUnit and raw log artifacts.
- Check workflow inputs and signing exposure before any authorized
  dispatch, including `publish=false` with empty `diagnostic_toolchain`
  and `architectures=both` signing behavior.

## Acceptance criteria

Validate amd64 first. Check both channels and backends, suite discovery,
timing, zero unexpected skips or pending cases, sandbox evidence and
report integrity. An amd64 full matrix may publish without arm64
infrastructure. Never accept QEMU or emulated arm64 results for
publication; require non-emulated native arm64 validation on an
authorized host for any arm64 package. Failed, canceled, empty, absent
or inconsistent results block advancement. Report the first cause,
revision, checks and blockers. Stop repeated identical failures.

## Common failures

- A documentation-only edit skips docs checks, a script edit skips
  strict tool checks, or missing optional tools are reported as passing.
- A run is diagnosed from `--log-failed` snippets alone, without checking
  the run SHA, complete logs, original artifacts or report identity.
- The openbsd suite minimum or lifecycle probe no longer covers IPC
  negative, split-worker, reaping or RTS cases.
- A `publish=false` dispatch unexpectedly requests signing, or emulated
  arm64 results are treated as release evidence.

## Expected result

Report the exact revision, commands actually run, tool availability,
suite and report findings, the first cause of any failure, checks
passed or blocked, unresolved blockers and pending native validation.
State clearly which platform claims remain unverified and what evidence
is required next.
