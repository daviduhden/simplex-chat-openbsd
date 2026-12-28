# Static analysis

These checks run without compiling, booting a VM or downloading sources
when caches are not already populated. They provide review evidence only;
they never prove native behavior, runtime linkage, sandbox enforcement,
package installation or release readiness.

## Scope-to-check matrix

| Changed scope | Required static checks |
| --- | --- |
| Documentation, guides, manuals, skills, examples | `perl scripts/check-docs.pl`; `mandoc -Tlint -W warning man/*.1` when manuals change; `git diff --check` |
| Manifests, versions, projects, package lists | `perl scripts/check-manifests.pl`; `perl scripts/check-docs.pl` |
| Scripts, workflow YAML, rc.d files | `STRICT_TOOLS=1 sh scripts/check-static.sh` when tools are available; individual commands below to isolate failures |
| Patches or source inputs | Offline clean patch replay with `scripts/prepare-sources.pl`; `perl scripts/check-manifests.pl`; `perl scripts/check-docs.pl` for changed docs |
| Toolchain inputs or patches | Offline `scripts/prepare-toolchain.pl` replay per channel and architecture; manifests and docs checks |
| Workflows or release scripts | `actionlint` on changed workflows; `STRICT_TOOLS=1 sh scripts/check-static.sh`; review with [github-actions.md](github-actions.md) |
| Any change before commit | `git diff --check` and `git diff --cached --check` for staged changes |

## Exact commands

From the repository root.

```sh
perl scripts/check-docs.pl
mandoc -Tlint -W warning man/*.1
perl scripts/check-manifests.pl
perl tests/run-tests.pl
git diff --check
git diff --cached --check
```

Full static validation, including script syntax, ShellCheck, actionlint,
YAML validation, documentation, manifests and script tests:

```sh
STRICT_TOOLS=1 sh scripts/check-static.sh
```

Without `STRICT_TOOLS=1`, missing optional tools are reported as skipped.
With `STRICT_TOOLS=1`, missing `ksh`, `shellcheck`, `actionlint`, `mandoc` or
`ruby` (with YAML support) fails the run; `git` is also required when running
the checks in a Git checkout. Do not report a strict
run as passing when a required tool was missing.

Individual syntax commands when isolating a failure:

```sh
perl -c scripts/snapshot.pl
sh -n scripts/check-static.sh
ksh -n rc.d/smp_server
shellcheck -x -s sh scripts/*.sh
actionlint .github/workflows/native-release.yml
```

## Offline patch replay

Use an existing digest-addressed source cache and a fresh, nonexistent
destination for each tree. This replays application patches without
network access for both profiles and both backends.

```sh
(
    set -eu
    : "${cache:?Set cache to the source cache directory}"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    export SOURCE_OFFLINE=1
    for backend in sqlite postgresql; do
        for profile in chat mq; do
            perl scripts/prepare-sources.pl \
                "$profile" "$work/$profile-$backend" "$cache" "$backend"
        done
    done
)
```

Toolchain replay uses existing caches and fresh destinations for each
channel and architecture:

```sh
(
    set -eu
    : "${cache:?Set cache to the source cache directory}"
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    export SOURCE_OFFLINE=1
    perl scripts/prepare-toolchain.pl "$work/toolchain" "$cache" stable amd64
)
```

Inspect diagnostics with `scripts/PatchResult.pm`; reject reversals,
offsets, fuzz, backups and rejects. A clean patch exit alone is not
enough. If a cache is missing, do not download or build locally unless the
task authorizes acquisition; report the missing prerequisite instead.

## Reporting rules

- State the exact revision, commands, exit status and tool versions or
  availability remarks. Report skipped tools honestly.
- Never claim native verification, sandbox enforcement or arm64 support
  from static checks.
- Do not treat filtered diagnostics, partial checks or reused compiler
  runs as release evidence. See [testing-policy.md](testing-policy.md).
- Keep static checks non-destructive. Do not leave generated trees,
  temporary files or changed manifests behind.
