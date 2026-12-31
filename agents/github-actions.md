# GitHub Actions

## Manual-only workflows

Both `.github/workflows/native-release.yml` and
`.github/workflows/toolchain.yml` are triggered only by
`workflow_dispatch`. Never add `push`, `pull_request`, `schedule`,
`workflow_run` or other automatic triggers. Pin external actions to
immutable full commit IDs and keep repository permissions read-only except
for the explicit publication job. Keep concurrency serialized without
canceling in-progress publication.

## Authorization

- Dispatching a workflow, approving an environment, canceling or rerunning
  a run, publishing a release, or creating or pushing a tag requires
  explicit current user authorization for that action.
- Never infer authorization from an earlier task, an existing pending run
  or a general request to fix code.
- Signing authorization is required even when `publish=false` and
  `diagnostic_toolchain` is empty: that configuration still runs signing
  jobs for unsigned candidates.
- When authorization is absent, stop and report the proposed command,
  inputs and signing exposure instead of executing it.

## Input constraints

`native-release.yml` inputs:

| Input | Allowed values and rules |
| --- | --- |
| `channel` | `both`, `stable`, `current`; publication requires `both` |
| `backend` | `both`, `sqlite`, `postgresql`; publication requires `both` |
| `architectures` | `amd64` or `both`; publication preflight rejects `both` |
| `diagnostic_toolchain` | Empty or a prior completed native run ID whose toolchain build succeeded; nonempty disables publication and candidate signing and is for diagnostics only |
| `rebuild` | Boolean; only for a new revision with unchanged build inputs |
| `publish` | Boolean; true requires full amd64 matrix, fresh toolchain, main ref and valid UTC tag |

`architectures=both` runs QEMU-emulated arm64 after the amd64 gate.
Hosted arm64 jobs use CPU emulation in QEMU on x86_64; their reports are
diagnostic only. The publication preflight rejects `publish=true` with
`architectures=both`. Never weaken or remove that rejection. Native arm64
publication requires non-emulated validation on an authorized host and
reviewed workflow provenance support that is not yet implemented.

## Signing and secrets

- Store the unencrypted signify secret key only as the `SIGNIFY_PACKAGE_KEY`
  secret in the restricted `package-signing` environment. Never expose,
  print, log, echo, pass on command lines or commit key material.
- The sign job validates unsigned candidates, embeds and verifies the
  signature against the pinned public key, and updates package digests.
  Never distribute intermediate `candidate-*` artifacts.
- With an empty `diagnostic_toolchain`, signing jobs run even when
  `publish=false` or the matrix is partial. Review that exposure before
  dispatch and confirm authorization covers signing.
- With `architectures=both`, `sign-arm64` also signs QEMU-emulated arm64
  candidates because its condition only checks the architecture selection
  and empty `diagnostic_toolchain`. Publication preflight rejects both
  architectures for publication, but signing still occurs; treat this as
  sensitive and require explicit authorization.
- Never pass secrets into OpenBSD guests, build scripts running untrusted
  code, logs or workflow artifacts. Do not modify signing scripts or
  environment restrictions without independent security review.

## Diagnostics

Use read-only `gh` inspection to diagnose completed runs. Do not trigger,
cancel, rerun or approve anything without current authority. Never print
secrets, private messages or connection strings from logs.

```sh
gh run list --workflow native-release.yml --limit 5
gh run view RUN_ID --json headSha,conclusion,jobs
gh run view RUN_ID --log-failed
gh run view RUN_ID --log
gh run download RUN_ID --pattern 'report-*' --dir reports
```

Check the exact run SHA against `main`, inspect full logs as well as
failed excerpts, and verify suite artifacts with `.github/ci/report.py`.
Filtered logs are diagnostic aids, not release evidence. See
[testing-policy.md](testing-policy.md) and
[release-policy.md](release-policy.md).
