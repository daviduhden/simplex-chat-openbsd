# Testing and native validation

This guide combines the suite inventory, native validation procedure and
privilege-separation test matrix. The presence of a test, probe or passing
local check does not establish a passing native result. Release evidence
must come from the exact `main` commit, architecture, OpenBSD channel and
storage backend under review. Require complete, matching reports on
stable and current with both backends on amd64 before publishing an amd64
package. An amd64 release may publish without arm64 infrastructure. Never
publish QEMU or emulated arm64 output; native arm64 publication requires
the same complete results from non-emulated validation on an authorized
arm64 host at the same main SHA, plus native runner and provenance support
that the current workflow does not implement. Record any emulation
explicitly. A successful package lifecycle run covers only the checks in
that run and cannot certify the Cabal suites. See the
[historical release evidence](release-evidence.md) for completed checks on
a particular tag and the [continuous integration reference](continuous-integration.md)
for workflow mechanics.

## Validation status terms

| Status | Meaning |
| --- | --- |
| `implemented` | Code, scripts, services, patches or probes exist in the repository for the described behavior. |
| `static` / `static-only` | Offline checks such as documentation, manifest, patch, shell and workflow validation pass. Static checks do not execute native code or prove runtime confinement. |
| `native-test-present` | A suite, lifecycle probe or smoke test exists for the behavior and can run on an authorized OpenBSD host or manual workflow. |
| `current-commit-required` | Publication or validation of a change requires complete matching reports for the exact `main` commit, run, channel, architecture and backend. Results from another commit or earlier release do not qualify. |
| `experimental` | The feature is opt-in, disabled by default and not yet accepted as production-ready. The XFTP split file-store worker is experimental. |
| `pending arm64` | No non-emulated native arm64 runner, provenance path or accepted validation exists. Hosted QEMU arm64 output is diagnostic only and cannot publish. |

## Evidence selection

Use the recorded run, exact tag or commit and matching artifacts.

| Question | Where to look |
| --- | --- |
| Did the private compiler survive relocation? | Toolchain build, restore and validation logs for the same channel and CPU |
| Did the product build against the intended libraries? | `BUILDINFO`, `plans/*.json`, `*.ldd` and `*.version` under the runtime metadata directory |
| Which upstream examples ran? | Chat, MQ and openbsd suite logs and JSON counts |
| Was this exact package installed and exercised? | Lifecycle report, signed package name and SHA-256 |
| Did the selected architecture pass? | `validation-amd64.json` from the run and commit; `validation-arm64.json` only for a future non-emulated native arm64 path |

The standalone [toolchain workflow](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/workflows/toolchain.yml)
can isolate compiler problems on amd64. A full
[native release dispatch](release-process.md) builds its own toolchains.
Do not substitute results from a different run. Package tests are
destructive. Use a disposable guest with no real accounts, databases,
service configuration or signing keys.

The historical `2026-12-27` run predates the current expanded suites,
signing path, report validator, exact promise comparisons, separate IPC
rejection probes and directory validation changes. Its results describe
only that unsigned release and its tag. Testing the current commit is
required before publication; previous releases do not certify it.

## Source and runner map

The archive digests in [sources/chat.tsv](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/sources/chat.tsv) and
[sources/mq.tsv](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/sources/mq.tsv) identify the reviewed trees. Each
project defines one Cabal `exitcode-stdio-1.0` suite.

| Package and source | Target and entry point | Upstream workflow |
| --- | --- | --- |
| [SimpleX Chat 7.2.0.1](https://github.com/simplex-chat/simplex-chat/tree/e016808e7f5cab2f2856979b4e67a62f17122d26) | `simplex-chat:test:simplex-chat-test`, `tests/Test.hs` | [build.yml](https://github.com/simplex-chat/simplex-chat/blob/e016808e7f5cab2f2856979b4e67a62f17122d26/.github/workflows/build.yml) |
| [SimpleXMQ 7.2.2.0](https://github.com/simplex-chat/simplexmq/tree/cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5) | `simplexmq:test:simplexmq-test`, `tests/Test.hs` | [build.yml](https://github.com/simplex-chat/simplexmq/blob/cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5/.github/workflows/build.yml) |
| [openbsd 3.0.0](https://github.com/daviduhden/haskell-openbsd/tree/d081b2444b95a6536bc894b39dd61083e94bf340) | `openbsd:test:openbsd-tests`, `test/Spec.hs` | [ci.yml](https://github.com/daviduhden/haskell-openbsd/blob/d081b2444b95a6536bc894b39dd61083e94bf340/.github/workflows/ci.yml) |

Chat vendors the same MQ snapshot in this revision: MQ
`cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`, which differs from Chat's
named MQ commit `26ca36fe8a8c80bcaccad5c917f17d112c5e683b` only by a CI
workflow PostgreSQL fsync change. The current snapshot is package
`20270102` with source epoch `1798734832`; both manifests pair the
latest master snapshots, including when Chat upstream still references
an older MQ tag. Check the two pins independently after every update.
Reconcile each Cabal file, test entry point, fixture directory, workflow
and local `patch-tests_*` series. Record changes in flags, external
programs and pending cases. Keep test selection explicit. The upstream
test selection script can select only some examples, retry failures or
return success without running examples in reduced mode.

The private test toolchain is GHC 9.14.2 and cabal-install 3.16.1.0.
`sources/common.project` pins the Hackage index state to
`2026-11-28T00:00:00Z`; `scripts/build-tests.sh` derives the value for
native jobs and the openbsd diagnostic project must use the same value.

## Coverage by configuration

| Test build | Coverage to check |
| --- | --- |
| Chat, both stores | Protocol, JSON, markdown, views, image handling, names, profiles, direct and group messages, relays, file transfer, remote sessions, directory bot, store service and simulated providers |
| Chat, SQLite | Chat and agent SQLCipher stores, schema and foreign key index checks, migration round trips, statement-cache and close/reopen behavior, mobile API, WebRTC encryption and bot API generation; upstream query-plan examples are Linux-only and their fixtures cover the new batched chat-list/current-member SQL |
| Chat, PostgreSQL | `+client_postgres` on Chat and vendored MQ, chat and store service PostgreSQL schema dumps, migrations and per-client database clones |
| MQ, both server builds | Encoding, crypto, protocol versions, storage logs, batching, retries, locks, TLS, SMP in memory, proxies, agent API, name resolution, XFTP, web, reports and remote control |
| MQ, SQLite | `-client_postgres -server_postgres`, SQLite agent migrations, schema dump, foreign key index checks, statement-cache reuse, close/reopen serialization, savepoint rollback and temporary files |
| MQ, PostgreSQL servers | `-client_postgres +server_postgres` retains SQLite agent tests and adds database-backed SMP, notifications, proxy, XFTP operations and migrations |
| MQ, PostgreSQL agent | Upstream also tests `+client_postgres +server_postgres +slow_servers`. This extra configuration covers the agent PostgreSQL schema and delayed XFTP responses. The manual release workflow does not currently run it; track and verify it separately from both server packages. |
| openbsd, `+openbsd80` | Promise serialization, invalid input, pledge, unveil, descriptor and process behavior, credentials, privilege dropping, chroot, random and memory interfaces, plus local IPC framing, descriptor passing, malformed-frame rejection, relative removal and native spawn tests. |

## Preparing an isolated test run

Use a disposable OpenBSD build host or the manual workflow. Use the
private GHC 9.14.2 and cabal-install 3.16.1.0 environment from
`scripts/build.pl`. Start with an unprivileged user, a fresh home, a
private Cabal directory per profile and backend, and separate writable
copies of the verified sources. Prepare each combination with
`perl scripts/prepare-sources.pl PROFILE NEW_TREE CACHE BACKEND`, where
`PROFILE` is `chat` or `mq` and `BACKEND` is `sqlite` or `postgresql`.
Both Hspec runners clear `tests/tmp`. Keep fixtures, generated files,
embedded web sources and scripts in their original relative locations.
Use a routing domain with local loopback and no external network access.
Run one suite at a time and bound execution and cleanup.

The release project defaults to `tests: False`. Enable `tests: True` only
for the package under test in its disposable Cabal project. Keep
`-client_library` for the tested package. Chat's `tests/ChatClient.hs`
starts SMP and XFTP in process. **Switch its vendored MQ to
`-client_library` in the test copy** to expose the server modules. Keep
`-server_postgres` there and match Chat's agent store. The shipping Chat
build retains `+client_library`. For standalone MQ tests, add
`+slow_servers` to the `simplexmq` flags in both variants, matching
`scripts/build-tests.sh`. Do not reuse the test plan for packages.

Both Hspec suites require Hspec 2.11, QuickCheck 2.14 and generic-random
1.5. MQ also requires hspec-core 2.11, HUnit 1.6 and main-tester 0.2.
Acquire transitive test dependencies at the pinned index state and retain
the plan, metadata revisions and hashes. An executable-only Cabal cache
may be incomplete. Confirm an offline solve and build before claiming
reproducibility.

### Database prerequisites

- Install the SQLite CLI for `.schema` and `.lint fkey-indexes`
  alongside system SQLCipher. Review generated SQL and API file changes
  against the clean tree. Preserve upstream migration comparison exceptions
  listed in the respective `Test.hs` and schema dump modules. Schema dump
  tests compare raw `.schema` output and the checked-in fixture after
  canonicalizing whitespace, SQL comments and punctuation spacing outside
  quoted text; they use temporary files instead of rewriting fixtures.
- **Never connect these suites to an existing PostgreSQL cluster.** The
  helpers terminate connections and drop databases and roles before and
  after tests. Even a filtered Chat run initializes the PostgreSQL fixture
  before Hspec selects examples. Discard the whole cluster on exit.
- Use matching server and client tools, including `pg_dump` and `pgcrypto`.
  [Pinned postgresql-simple](https://github.com/simplex-chat/postgresql-simple/blob/b82b7742b052d6a8588e03552f35e6d32a6e6d5d/src/Database/PostgreSQL/Simple/Internal.hs)
  sets `defaultConnectInfo` to `127.0.0.1:5432`. Admin helpers use
  `postgres` on database `postgres`. Hostless fixture URIs also need
  `PGHOST=127.0.0.1` for that endpoint. Verify all connections reach the
  isolated cluster before running. The package test's socket-only cluster
  and peer roles do not satisfy these defaults.
- Chat uses `test_chat_user`, `test_chat_db`, `test_chat_template` and
  temporary clones. MQ uses the role/database pairs ending in `_user`
  and `_db` with prefixes `test_server`, `ntf_test_server`,
  `test_xftp_server` and, for the PostgreSQL agent, `test_agent`.
  Upstream Linux jobs use PostgreSQL 17 for Chat and 15 for MQ with
  connection limits of 3,000 and 500 respectively. The manual release
  harness configures the disposable OpenBSD cluster with those limits,
  disables `fsync` and full-page writes, uses minimal WAL without
  archiving or WAL senders, disables autovacuum, reduces checkpoint
  frequency and work-memory limits, and adds a small swap file when the
  guest disk has room. It assigns `_postgresql` to the raised
  `postgresql` login class (`maxproc` 4096, `openfiles` 4096) and raises
  SysV semaphore, process, thread and file limits. It also sets
  `kern.somaxconn` to 1024 so `listen(2)` accepts the MQ proxy stress
  test's 500 concurrent sessions instead of clamping to the default 128,
  installs a text `/etc/login.conf.d/pbuild` fragment that raises the
  builder's `openfiles` limit from 512 to 4096 for that stress test and
  concurrent Chat/PostgreSQL sockets, and checks the active `ulimit -n`
  before running the suite. The fragments are not passed to `cap_mkdb`
  individually because their `tc=` references resolve through
  `/etc/login.conf`. Test fixtures lower each PostgreSQL priority and
  normal connection pool to four connections, and test service helpers
  close both chat and agent stores after cancellation to bound backend
  memory, descriptors and connection churn. SQLite schema verification
  normalizes `--` comments, whitespace and punctuation spacing and
  compares raw `.schema` dumps in temporary files instead of rewriting
  fixtures. PostgreSQL schema verification uses a temporary file and
  closes its connection pool instead of leaking backends. The harness
  prints periodic guest resource samples and, on failure, the
  PostgreSQL log tail, guest memory/swap state and kernel message tail.
  Record the actual server versions, resource limits and job count for
  the guest.

## Native entry points

On a disposable OpenBSD guest, the manual test job uses
`ksh scripts/test-upstream.ksh CHANNEL ARCH BACKEND SUITE` from the
repository root as root. The suite is `chat`, `mq` or `openbsd`; the
script also expects the packaged `toolchain/` artifact directory used by
`scripts/toolchain-vm.ksh validate`. [scripts/build-tests.sh](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/build-tests.sh)
prepares a separate component build. The Chat build invokes
`sh scripts/test-chat-web.sh /absolute/path/to/tree/main` before Hspec.
It uses Node 22 or later, installs the upstream npm lock with lifecycle
scripts disabled, stages the source, tests and mock server in a temporary
sibling directory, runs the badge web tests and builds the site. Only the
resulting `dist` is moved into the test tree. For offline use prefill the
npm cache and set `npm_config_cache` and `SIMPLEX_OFFLINE=1` for that step.

The job first validates the restored toolchain in the guest. The
openbsd suite uses a separate project under `haskell-openbsd/` with
`+openbsd80` and tests enabled. `scripts/build-tests.sh` runs `cabal
update` for this online native job; the offline application build path
is `scripts/build.pl` with `SIMPLEX_OFFLINE=1`. The MQ web fixture uses
`sources/xftp-web.lock.json` and a separate Node dependency tree.
Guest package installs go through `scripts/pkg-add-retry.sh`, which
retries transient mirror or truncated-archive failures up to three times
after removing recorded partial packages; package installation still
fails closed after the final attempt.

The openbsd suite runs as root inside the disposable guest for identity,
chroot and set-ID probes; other suites run as the unprivileged test
account inside routing domain 99. A non-root diagnostic openbsd pass
leaves root-only cases unverified.

## Diagnostic commands

These examples assume the preceding setup and a populated offline cache.
Start each block in its prepared `main/` directory. Put the private
`TOOLCHAIN_PREFIX/bin` first in `PATH` and set the matching `CABAL_DIR`.
They illustrate component selection. A filtered result covers only the
named examples.

```sh
set -eu
target=simplex-chat:test:simplex-chat-test
cabal v2-build --offline "$target"
suite=$(cabal list-bin "$target")
timeout -k 30s 600s "$suite" --no-color --fail-on=empty --jobs=1 --match 'SimpleX chat protocol'
```

```sh
set -eu
target=simplexmq:test:simplexmq-test
cabal v2-build --offline "$target"
suite=$(cabal list-bin "$target")
timeout -k 30s 1200s "$suite" --no-color --fail-on=empty --jobs=1 --match 'Core tests'
```

For full validation use the workflow runner and its fixture policy.
Never use a filtered diagnostic as a release result. Capture Hspec's
example, failure and pending counts and the process exit status. Preserve
the selected paths, seed, `CI` value and timeout. Treat missing summaries,
empty selections, pending mandatory examples and timeouts as incomplete.

For the openbsd suite, start in the MQ test tree's `main/` directory.
Create a separate project in a fresh copy. The package defaults to
`-openbsd80` without the explicit flag.

Use the same dated `index-state` as `sources/common.project`; the current
value is shown here. `scripts/build-tests.sh` derives it for native jobs.

```sh
set -eu
cd ../haskell-openbsd
test ! -e cabal.project
test ! -e cabal.project.local
cat >cabal.project <<'EOF'
packages: .
index-state: 2026-11-28T00:00:00Z
package openbsd
  flags: +openbsd80
  tests: True
EOF
target=openbsd:test:openbsd-tests
cabal v2-build --offline "$target"
suite=$(cabal list-bin "$target")
timeout -k 30s 600s "$suite"
```

The openbsd runner compiles C probes at runtime. It needs `cc`, static
linking support, executable temporary storage and `test/fixtures`.
The local patch prints the registered case count before the individual
`ok`, `SKIP` and `FAIL` lines. The manual job runs this suite as root
inside its disposable guest for identity, chroot and set-ID tests.
A non-root diagnostic pass leaves those cases unverified. The local IPC
tests require the OpenBSD socketpair/SCM_RIGHTS interfaces and are skipped
on non-OpenBSD hosts with the rest of the runtime suite.

`scripts/build-tests.sh` builds the test binary outside the release
project and package cache. Do not ship an executable from a test plan.

## Exclusions and evidence

- MQ's **Server CLIs** group stays enabled. The local patch starts SMP
  and XFTP in separate processes so each applies its own irreversible
  pledge and unveil restrictions. The parent test runner keeps access to
  the fixtures it needs for certificate rotation and cleanup.
- Chat retains the broadcast bot example. The bot consumes controller
  events independently of the interactive REPL. The OpenBSD patch enables
  the SQLite store service schema checks even with `CI=true`. The
  upstream `Save query plans` examples stay Linux-only because the
  SQLCipher planner differs on OpenBSD; omit them on OpenBSD instead of
  marking them pending, and keep the platform guard in `tests/Test.hs`.
  The SQLite suite timeout allows four hours for this long suite. The current
  snapshot updates query-plan fixtures for batched chat-list and
  current-member SQL along with builder and statement-cache changes.
  Schema dump
  comparisons use temporary files and never overwrite the checked-in
  fixtures. Remote session tests bind local host addresses to loopback,
  and mobile image-fd tests open image descriptors without GHC's file
  lock wrapper.
- MQ retains both the six- and 200-subscription batching cases.
  The runner sets `CI=true` to include the 500-by-20 proxy case and
  enables `+slow_servers` for delayed responses. The WebSockets server
  group is commented out upstream. The rewritten CLI test patch keeps
  the new report opt-in and webhook cases in fresh server children,
  including the report worker shutdown path and external webhook
  receiver. The current snapshot adds no new SQL migration; PostgreSQL
  runs must continue to cover migration `20261225_operator_reports`, and
  store-log tests must check legacy and new report records and backup
  retention. SQLite tests must cover statement-cache reuse, close/reopen
  serialization, savepoint rollback and metadata-preserving migration
  backup files.
- Upstream uses Node 22 to build Chat's `apps/simplex-store-service/web`
  and MQ's `xftp-web`. Missing builds leave examples pending. MQ still
  checks web source hygiene. Verify the assets before accepting either
  result. Report external integrations separately as described below.
- [Static checks](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/check-static.sh),
  [toolchain smoke tests](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/run-native-tests.sh) and the
  [installed package lifecycle](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/test-packages.sh)
  provide separate evidence. The latter exercises service startup, worker
  IPC and malformed-frame failure, exact promise checks, restart,
  [local messaging and file transfer](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/test-chat.pl) including a
  split-worker upload and download, removal and state preservation.
  Attach results to the exact workflow SHA, system snapshot, architecture
  and backend. Keep skipped cases, untested upgrades, additional
  configurations and other architectures explicit in the report.

## Names web application fixture

Chat's [NamesPageService.hs](https://github.com/simplex-chat/simplex-chat/blob/e016808e7f5cab2f2856979b4e67a62f17122d26/tests/Bots/StoreService/NamesPageService.hs)
registers `/Names page against the store service/` as an Hspec example.
The ordinary Hspec discovery and execution commands both apply
`--skip="Names page against the store service"` as their only exclusion.
This excludes one server fixture. The remaining store service, names
and provider tests stay enabled. With no `NAMES_PAGE_RUN_DIR` and
`NAMES_PAGE_CONTROL_PORT` that fixture reports pending. With both, it runs
a service and control listener until stopped.
It has no standalone success assertion. The separate
[upstream names-e2e scope](https://github.com/simplex-chat/simplex-chat/blob/e016808e7f5cab2f2856979b4e67a62f17122d26/scripts/ci/README.md#names-e2e)
starts that fixture in the background for changed paths. Playwright
checks the pages against fake payment providers and a local chain.
Only results from those browser cases can demonstrate that coverage.

The [contract runner](https://github.com/simplex-chat/simplex-chat/blob/e016808e7f5cab2f2856979b4e67a62f17122d26/scripts/store-service/dev/contract-run.sh)
uses Bash 5.1+, curl, Node 22.18+, Vite, Chromium and Playwright,
a local Anvil chain and compiled ENS contracts. The default local ports
are 8545, 8180–8182, 8098, 8099 and 5173. The
[webapp Dockerfile](https://github.com/simplex-chat/simplex.domains/blob/0f82e86eda47a96eeed5ab78a4f513d9e1228342/webapp/dev/Dockerfile)
at Chat's submodule pin fetches a **Linux** Foundry v1.5.1 binary and
builds [ENS contracts](https://github.com/simplex-network/ens-contracts/tree/f404e32faa5db111844be3c12aebf700a46558cc)
with pnpm 9 and Hardhat. The OpenBSD profile does not provision this
submodule or toolchain. [Playwright's supported systems](https://playwright.dev/docs/intro#system-requirements)
exclude OpenBSD. This external integration remains unverified. Report
its status outside the Hspec counts. The badge web build does not
exercise the names webapp.

## Privilege-separation testing

No static check proves syscall confinement or descriptor ownership. The
repository combines fast static checks, OpenBSD unit tests and a
destructive installed-package lifecycle test. All native runs belong on
disposable OpenBSD guests; the tests never run on a developer workstation.

### Haskell binding suite

The pinned `openbsd` package suite, built with `+openbsd80`, includes
native and pure tests in `test/Spec.hs`:

- socket-pair close-on-exec checking;
- zero-length, maximum-payload and oversized frame validation;
- clean frame-boundary EOF, negative descriptor rejection and closed-peer
  send failure;
- descriptor passing, receiver ownership and `FD_CLOEXEC` preservation;
- malformed magic, version, flags, reserved byte, oversized and truncated
  frames failing closed;
- `unlinkAt` relative removal, final-symlink protection and invalid names;
- promise-name serialization and rejection;
- native `spawnPledged` execution, exec-promise enforcement, rejected
  invalid descriptors/arguments/environments/promises, synchronous setup
  errors and spawning with standard descriptors closed.

Run the complete suite as root inside an isolated OpenBSD guest through
the normal manual workflow. The runner prints `OpenBSD cases: N`; report
validation requires all registered cases to pass with no skips. Native
tests that use `forkProcess` remain separate from the production C
fork/exec helper.

### Static checks

`STRICT_TOOLS=1 sh scripts/check-static.sh` validates documentation,
manifests, patch safety, script tests and repository diffs. The static
suite checks:

- mirrored patch groups are identical and exact replay is required;
- failed worker/protocol tests require nonzero worker exit for oversized
  and truncated frames, while clean EOF exits normally;
- parent and worker promise strings match the least-privilege matrix;
- server source paths are exact configuration files and writable rules
  cannot overlap read-only credentials;
- no `exec`, `error`, `proc`, `id`, `chown` or `prot_exec` is present in
  serving promise sets;
- `SIMPLEX_PRIVSEP` documentation and `haskell-openbsd` provenance stay
  synchronized.

### Installed-package lifecycle

`scripts/test-packages.sh` runs as root in a fresh OpenBSD guest from
the repository root in routing domain 99. Invoke it as
`sh scripts/test-packages.sh /absolute/path/to/simplex-openbsd-*.tgz`;
the package needs a sibling `.tgz.sha256` manifest, and the script uses
the repository-relative `docs/simplex-openbsd-pkg.pub` and
`scripts/test-chat.pl`. In normal mode it verifies the embedded package
signature, installs the signed package and dependencies, and creates
disposable `_simplexsmp`, `_simplexxftp` and client accounts. The
`--diagnostic` path accepts an unsigned candidate from the compiler
diagnostic build with `pkg_add -I -D unsigned` and is never release
evidence. The lifecycle probes:

1. SMP and direct XFTP process count, UID, routing domain, `p/U` state
   flags, exact pledge sets and removal of temporary service processes.
2. PostgreSQL connection rejection for service files, invalid ports and
   traversal socket hosts; default services work with the dedicated
   roles and a disposable socket-only cluster.
3. XFTP configuration rejection for invalid `SIMPLEX_PRIVSEP`, store
   overlap, symlinked store roots, unsafe store mode and wrong store
   ownership.
4. The installed worker directly over a private socket pair: handshake,
   nested lookup, invalid paths, symlink handling, removal, clean EOF
   exit and rejection of oversized or truncated frames (with nonzero
   worker exit on protocol failure).
5. The default service lifecycle, restart, local message persistence and
   file transfer, followed by the experimental split service with one
   parent and one worker child. The client repeats a send and receive
   while the worker owns the store, verifying the write/digest/read path,
   and the harness checks orderly `SIGTERM` exit, worker reaping and
   process cleanup. The split parent and direct worker probe run with
   `+RTS -N2`, while the default rc.d services exercise the
   single-capability default.
6. Package installation, ownership, linkage, version ordering, installed
   files, SQLCipher plaintext header rejection and removal checks.
   Removal retains configuration, fingerprints and downloaded files.

### Required native matrix

Record each result against the same commit, architecture and backend:

| Scope | Required observation |
| --- | --- |
| amd64, stable and current, both backends | Required on the current commit. The complete openbsd unit suite, package lifecycle and upstream suites pass with complete reports. |
| arm64, stable and current, both backends | Pending native infrastructure and workflow provenance. Only non-emulated validation on an authorized host is publishable; QEMU runs are diagnostic and are not release evidence. |
| Split XFTP | Worker opens/creates/reads/removes files, streams uploads and downloads, rejects malformed frames, exits nonzero on protocol failure, is reaped on shutdown and never falls back to direct access. |
| Path isolation | Negative probes show the parent cannot open the store root after sandbox, while the worker can only access its canonical root. |
| Authentication and environment | Worker environment is minimal; stdio behavior is as documented; set-ID execution and unsafe store ownership/mode are rejected. |
| PostgreSQL | Unix-socket peer and TCP/TLS/passfile cases work with explicit paths; service files, malformed settings and nonempty schema imports are rejected as documented. |
| RTS | The lifecycle probe covers the default single-capability services and `-N2` for the split parent and direct worker. Also run concurrent connection load, cancellation/timeouts and controlled resource limits; check for zombie workers, descriptor leaks and RTS runtime initialization under initial promises. |
| Recovery and failure | Interrupted uploads, expiry, delete/block, worker death during idle and active requests, full disk and permission failures are tested and the observed policy is documented. |

Process flags alone cannot enumerate unveiled paths. Use `ktrace(1)` or
equivalent native tracing on a disposable guest, together with positive
and negative filesystem probes, before claiming exact path coverage.
Update this guide and the validation record with actual results; do not
infer native behavior from static checks.

## Workflow artifacts and reports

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

On OpenBSD, enter the new package directory and run `sha256 -C` on each
manifest before extracting archives. Verify the
[package signature](../getting-started/installation.md)
independently. Inspect the reports before accepting an artifact. Signing
can finish before the upstream suites. A successful upload alone does not
establish a pass.

Check that each `result.json` names the expected commit, run, kernel,
architecture, variant and suite. Inspect the original `native.log` for
unexpected skips, crashes or timeouts. JUnit represents a suite invocation
as a single case. Use the JSON and raw logs for example counts.
The [validator](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/.github/ci/report.py) compares independent Hspec
discovery and execution totals, or the openbsd registration count and
individual outcomes, and enforces minimum counts of 100 for each Hspec
suite, 81 for openbsd (including the local IPC tests) and one for the
lifecycle. It compares counts across channels within an architecture.
Review changes
against previous baselines as well. A count above the minimum can still
hide a lost test. The JSON counts describe native examples; the package
lifecycle is a separate integration case, and Node fixture builds run
outside Hspec totals.

For a full amd64 run, the aggregation job downloads
`report-amd64-*` and writes `validation-amd64.json` from 16 invocations:
four suites for each of two channels and two backends. `publish.pl`
revalidates those reports against the dispatched commit, run, complete
counts and package digest; `.github/ci/report.py` enforces kernel shape
and suite minimum counts before aggregation. Reports from another run,
partial matrices, reused compilers, filtered diagnostics or emulated
arm64 cannot satisfy publication.

## Lifecycle package test details

The [lifecycle harness](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/test-packages.sh) needs root in a
fresh guest. It checks version ordering, installation, service ownership,
permissions and package removal. It creates a private routing domain
with loopback, initializes both relays and uses disposable Chat profiles.
The [client driver](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/scripts/test-chat.pl) checks messages, persistence
and file contents across a restart, then repeats a file upload and
download while the experimental split XFTP worker owns the store. The
harness also exercises the worker protocol directly, rejects malformed
frames with a nonzero worker exit, checks exact parent/worker promise
sets and verifies both roles stop. See the
[privilege matrix](../security/privilege-matrix.md) and
[IPC and descriptor rules](../architecture/ipc.md).

For PostgreSQL the package harness creates a socket-only cluster with
peer authentication. The upstream Hspec jobs create separate clusters
inside isolated routing domains. Their test roles can drop databases.
Never reuse production credentials or a shared database for either path.
See [database prerequisites](#database-prerequisites).

## Reproducing a toolchain or linkage problem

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

Inspect the [toolchain prerequisites](../building/toolchain.md), C ABI,
shared libraries and private package database if the loader fails. Verify
Template Haskell, hsc2hs, threaded RTS, FFI and linker behavior on the
target architecture. Never substitute an amd64 toolchain on arm64.

## Additional acceptance checks

These checks extend the automated matrix. Record each result separately.
Do not infer success from the lifecycle summary.

- **Confinement.** Compare `ps -axww -o pid,ppid,uid,stat,pledge,rtable,comm`
  with the [privilege matrix](../security/privilege-matrix.md) before and
  after restart. Check positive and negative path access from the confined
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
[arm64 checklist](../building/toolchain.md) for both channels. Build and
restore target-specific toolchains and repeat the suite and package
checks. QEMU or emulated arm64 reports are not publishable. The current
workflow has no native arm64 runner or provenance path and its preflight
rejects `publish=true` with `architectures=both`; native arm64
publication requires implementing and reviewing those paths before any
arm64 package can publish.
