---
name: simplex-validation
description: Check static invariants, review test coverage or diagnose a manual Actions failure.
---

# Validation

Locate the first failing boundary. Obtain the exact revision, workflow
inputs, permitted checks and platform matrix before drawing conclusions.

## Procedure

1. For documentation-only scope run `perl scripts/check-docs.pl`.
   Where script tests are allowed, run `STRICT_TOOLS=1 sh scripts/check-static.sh`.
   Check Perl, sh and ksh syntax, ShellCheck, actionlint, mandoc, manifests
   and clean patch replay. Never compile or run guests locally.
2. Read `docs/test-inventory.md`, `docs/privsep-testing.md`,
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
   applicable authorization, on the corrected main SHA. Never treat
   diagnostic compiler reuse as release evidence. With an empty
   `diagnostic_toolchain`, even a partial `publish=false` run requests
   signing. Verify that authorization covers signing before dispatch.

## Acceptance and common failures

Validate amd64 first. Check both channels and backends, suite discovery,
timing, zero unexpected skips or pending cases, sandbox evidence and
report integrity. An amd64 full matrix may publish without arm64
infrastructure. Never accept QEMU or emulated arm64 results for
publication; require non-emulated native arm64 validation on an
authorized host for any arm64 package. Failed, canceled, empty, absent
or inconsistent results block advancement. Report the first cause,
revision, checks and blockers. Stop repeated identical failures.
