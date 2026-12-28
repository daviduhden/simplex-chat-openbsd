# Testing policy

## No local native work

Never compile software, boot OpenBSD VMs, enter guests, run native test
suites or run destructive package lifecycle tests on the development
host. Builds and native tests happen only on authorized OpenBSD hosts or
manual GitHub Actions runs with current authorization. Static checks are
not native evidence. See [static-analysis.md](static-analysis.md) and
[development/testing.md](../docs/development/testing.md).

## Validation order and architecture policy

- Validate amd64 first across both OpenBSD channels (stable and current)
  and both storage backends (SQLite/SQLCipher and PostgreSQL).
- An amd64 full-matrix release may publish when native arm64
  infrastructure is unavailable.
- Never publish simulated, emulated or unvalidated arm64 packages.
- Arm64 publication requires non-emulated native arm64 validation on an
  authorized host, plus reviewed native runner and provenance support.
  The current workflow does not implement that path; hosted arm64 jobs
  use QEMU emulation and are diagnostic only.
- Never replace missing arm64 evidence with amd64, Linux or emulated
  results. Treat timeouts and canceled jobs as blockers.

## CI suites and required evidence

The manual `native-release.yml` workflow runs these suites in isolated
guests per architecture, channel and backend:

- `openbsd`: kernel and sandbox probes, including native IPC checks.
- `chat`: upstream Chat tests.
- `mq`: upstream MQ tests.
- `lifecycle`: signed package installation, services and loopback clients,
  plus XFTP worker IPC checks.

`.github/ci/report.py` records per-suite identity, kernel, counts,
sandbox description, duration and exit status, then validates complete
matrices. Required minimums live in `.github/ci/report.py`; keep the
`openbsd` minimum aligned with the IPC tests. Aggregation requires every
expected suite report for the selected architecture with no failed,
skipped, pending, missing or empty cases. Publication requires the full
amd64 matrix of both channels and both backends, including signed package
lifecycle reports. Inspect JSON, JUnit and raw log artifacts, not only
job conclusions. Details are in
[continuous integration](../docs/development/continuous-integration.md),
[testing](../docs/development/testing.md),
[release evidence](../docs/development/release-evidence.md) and
[privilege matrix](../docs/security/privilege-matrix.md).

## Regression tests and coverage

- Preserve all applicable tests and required suites. Never drop coverage,
  remove checks, accept unexpected skips or filter diagnostics to get a
  passing result.
- Add a regression check for each fixed defect. Script-style logic belongs
  in `tests/run-tests.pl` or the relevant suite; document native
  regressions in the testing guide and skill checks.
- Keep new tests deterministic and offline when they are static checks.
  For native tests, do not depend on production credentials, accounts or
  data; provide disposable isolated fixtures.
- After fixing a failure, look for equivalent cases and verify the
  earliest failing boundary. Stop repeated identical failures and report
  the cause instead of rerunning blindly.

## Diagnostic runs and release evidence

- `diagnostic_toolchain` reuses a prior native toolchain for diagnostics
  and suppresses publication. Diagnostic candidates, partial matrices and
  `publish=false` runs are not release evidence.
- Never use filtered logs, `--log-failed` output alone or reused compiler
  diagnostics as release evidence. Read complete logs and original suite
  artifacts.
- Do not expose keys, private messages, connection strings or live data
  when reporting logs or artifacts.
- Failed, canceled, empty, absent or inconsistent results block
  advancement. Report the first cause, exact revision, suites checked and
  remaining blockers. See [release-policy.md](release-policy.md).
