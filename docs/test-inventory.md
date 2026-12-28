# Native test inventory

This inventory describes source coverage and integration requirements.
The presence of a suite does not establish a passing result. Require
complete, matching reports on stable and current with both backends on
amd64 before publishing an amd64 package. An amd64 release may publish
without arm64 infrastructure. Never publish QEMU or emulated arm64
output; native arm64 publication requires the same complete results from
non-emulated validation on an authorized arm64 host at the same main SHA,
plus native runner and provenance support that the current workflow does
not yet implement. Record any emulation explicitly. A successful package
lifecycle run covers only the checks in that run. It cannot certify the
Cabal suites. See the [native runbook](native-validation.md) for
historical evidence.

## Source and runner map

The archive digests in [chat.tsv](../sources/chat.tsv) and
[mq.tsv](../sources/mq.tsv) identify the reviewed trees. Each project
defines one Cabal `exitcode-stdio-1.0` suite.

| Package and source | Target and entry point | Upstream workflow |
| --- | --- | --- |
| [SimpleX Chat 7.2.0.1](https://github.com/simplex-chat/simplex-chat/tree/3fd286b2a678121af3bea70f883f9d1da6317560) | `simplex-chat:test:simplex-chat-test`, `tests/Test.hs` | [build.yml](https://github.com/simplex-chat/simplex-chat/blob/3fd286b2a678121af3bea70f883f9d1da6317560/.github/workflows/build.yml) |
| [SimpleXMQ 7.2.2.0](https://github.com/simplex-chat/simplexmq/tree/ad705f55510defbded8849c1293cf018285458fb) | `simplexmq:test:simplexmq-test`, `tests/Test.hs` | [build.yml](https://github.com/simplex-chat/simplexmq/blob/ad705f55510defbded8849c1293cf018285458fb/.github/workflows/build.yml) |
| [openbsd 3.0.0](https://github.com/daviduhden/haskell-openbsd/tree/d081b2444b95a6536bc894b39dd61083e94bf340) | `openbsd:test:openbsd-tests`, `test/Spec.hs` | [ci.yml](https://github.com/daviduhden/haskell-openbsd/blob/d081b2444b95a6536bc894b39dd61083e94bf340/.github/workflows/ci.yml) |

Chat vendors the same MQ snapshot in this revision. Both manifests pair the
latest master snapshots, including when Chat upstream still references an
older MQ tag. Check the two pins independently after every update. Reconcile each Cabal file, test entry
point, fixture directory, workflow and local `patch-tests_*` series.
Record changes in flags, external programs and pending cases. Keep test
selection explicit. The upstream test selection script can select only
some examples, retry failures or return success without running examples
in reduced mode.

## Coverage by configuration

| Test build | Coverage to check |
| --- | --- |
| Chat, both stores | Protocol, JSON, markdown, views, image handling, names, profiles, direct and group messages, relays, file transfer, remote sessions, directory bot, store service and simulated providers |
| Chat, SQLite | Chat and agent SQLCipher stores, schema and foreign key index checks, migration round trips, query plans, mobile API, WebRTC encryption and bot API generation |
| Chat, PostgreSQL | `+client_postgres` on Chat and vendored MQ, chat and store service PostgreSQL schema dumps, migrations and per-client database clones |
| MQ, both server builds | Encoding, crypto, protocol versions, storage logs, batching, retries, locks, TLS, SMP in memory, proxies, agent API, name resolution, XFTP, web, reports and remote control |
| MQ, SQLite | `-client_postgres -server_postgres`, SQLite agent migrations, schema dump, foreign key index checks and temporary files |
| MQ, PostgreSQL servers | `-client_postgres +server_postgres` retains SQLite agent tests and adds database-backed SMP, notifications, proxy, XFTP operations and migrations |
| MQ, PostgreSQL agent | Upstream also tests `+client_postgres +server_postgres +slow_servers`. This extra configuration covers the agent PostgreSQL schema and delayed XFTP responses. Track it separately from both server packages. |
| openbsd, `+openbsd80` | Promise serialization, invalid input, pledge, unveil, descriptor and process behavior, credentials, privilege dropping, chroot, random and memory interfaces, plus local IPC framing, descriptor passing, malformed-frame rejection, relative removal and native spawn tests. |

## Preparing an isolated test run

Use a disposable OpenBSD build host or the manual workflow.
Use the private GHC 9.14.2 and cabal-install 3.16.1.0 environment from
[build.pl](../scripts/build.pl). Start with an unprivileged user, a fresh
home, a private Cabal directory per profile and backend, and separate
writable copies of the verified sources. Prepare each combination with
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

- Install the SQLite CLI for `.schema --indent` and `.lint fkey-indexes`
  alongside system SQLCipher. Review generated SQL and API file changes
  against the clean tree. Preserve upstream migration comparison exceptions
  listed in the respective `Test.hs` and schema dump modules.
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
  connection limits of 3,000 and 500 respectively. Size concurrency for
  the guest and record the actual versions, resource limits and job count.

## Native entry points

On a disposable OpenBSD guest, the manual test job uses
`ksh scripts/test-upstream.ksh CHANNEL ARCH BACKEND SUITE`. The suite is
`chat`, `mq` or `openbsd`. [build-tests.sh](../scripts/build-tests.sh)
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

## Diagnostic commands

These examples assume the preceding setup and a populated offline cache.
Start each block in its prepared `main/` directory. Put the private
`TOOLCHAIN_PREFIX/bin` first in PATH and set the matching CABAL_DIR. They illustrate
component selection. A filtered result covers only the named examples.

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

[Report validation](../.github/ci/report.py) compares independent Hspec
discovery and execution totals, or the openbsd registration count and
individual outcomes. Preserve `native.log`, `result.json` and `junit.xml`
for each suite and platform. JUnit represents each invocation as one
case. The JSON counts describe native examples. The package lifecycle
is a separate integration case. Node tests run during fixture preparation
and are outside the Hspec totals.

## Exclusions and evidence

- MQ's **Server CLIs** group stays enabled. The local patch starts SMP
  and XFTP in separate processes so each applies its own irreversible
  pledge and unveil restrictions. The parent test runner keeps access to
  the fixtures it needs for certificate rotation and cleanup.
- Chat retains the broadcast bot example. The bot consumes controller
  events independently of the interactive REPL. The OpenBSD patch enables
  the SQLite store service schema checks even with `CI=true`.
  The SQLite suite unconditionally compares both regenerated query
  plan files with their pinned contents. Preserve the diff from the
  first run if the system SQLCipher planner produces a different plan.
  Never retry against files overwritten by the failing test.
- MQ retains both the six- and 200-subscription batching cases.
  The runner sets `CI=true` to include the 500-by-20 proxy case and
  enables `+slow_servers` for delayed responses. The WebSockets server
  group is commented out upstream. The rewritten CLI test patch keeps
  the new report opt-in and webhook cases in fresh server children,
  including the report worker shutdown path and external webhook
  receiver. PostgreSQL runs must cover migration
  `20261225_operator_reports`; store-log tests must check legacy and new
  report records and backup retention.
- Upstream uses Node 22 to build Chat's `apps/simplex-store-service/web`
  and MQ's `xftp-web`. Missing builds leave examples pending. MQ still
  checks web source hygiene. Verify the assets before accepting either
  result. Report external integrations separately as described below.
- [Static checks](../scripts/check-static.sh), [toolchain smoke tests](../scripts/run-native-tests.sh)
  and the [installed package lifecycle](../scripts/test-packages.sh)
  provide separate evidence. The latter exercises service startup, worker
  IPC and malformed-frame failure, exact promise checks, restart,
  [local messaging and file transfer](../scripts/test-chat.pl) including a
  split-worker upload and download, removal and state preservation. Attach results to the exact workflow
  SHA, system snapshot, architecture and backend. Keep skipped cases,
  untested upgrades, additional configurations and other architectures
  explicit in the report.

## Names web application fixture

Chat's [NamesPageService.hs](https://github.com/simplex-chat/simplex-chat/blob/3fd286b2a678121af3bea70f883f9d1da6317560/tests/Bots/StoreService/NamesPageService.hs)
registers `/Names page against the store service/` as an Hspec example.
The ordinary Hspec discovery and execution commands both apply
`--skip="Names page against the store service"` as their only exclusion.
This excludes one server fixture. The remaining store service, names
and provider tests stay enabled. With no `NAMES_PAGE_RUN_DIR` and
`NAMES_PAGE_CONTROL_PORT` that fixture reports pending. With both, it runs
a service and control listener until stopped.
It has no standalone success assertion. The separate
[upstream names-e2e scope](https://github.com/simplex-chat/simplex-chat/blob/3fd286b2a678121af3bea70f883f9d1da6317560/scripts/ci/README.md#names-e2e)
starts that fixture in the background for changed paths. Playwright
checks the pages against fake payment providers and a local chain.
Only results from those browser cases can demonstrate that coverage.

The [contract runner](https://github.com/simplex-chat/simplex-chat/blob/3fd286b2a678121af3bea70f883f9d1da6317560/scripts/store-service/dev/contract-run.sh)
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
