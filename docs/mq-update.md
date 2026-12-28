# SimpleXMQ source review for December 28, 2026

The [SimpleXMQ master commit](https://github.com/simplex-chat/simplexmq/commit/ad705f55510defbded8849c1293cf018285458fb)
at 2026-12-28 10:55:17 UTC declares version `7.2.2.0` in
`simplexmq.cabal`. It replaces [the previous snapshot](https://github.com/simplex-chat/simplexmq/commit/2ae51aa7b2f4132ef66e59ea36080b53867cadf6)
at `7.2.0.2`. The new archive has SHA-256
`b886d4321dc342be394f9b2d3f6cdfcf890841caeb8271718815c69ab1783cc9`;
the previous archive had SHA-256
`3357073bd9788c426626209a7ca15289c8df232fdbdfa2e336406a9f5a090ccf`.
Chat independently selects this same revision through the local
manifest pairing described in the [Chat source review](chat-update.md).

## Changes affecting the port

- Operator reports and report webhooks are expanded. `QueueReport` gains
  `fromAdmin`; reports and reported queues are linked many-to-many with
  new report actions and admin commands. A persistent webhook worker
  posts JSON updates with bounded size, timeout and retry behavior.
  `[WEB] report_webhook` and `report_webhook_auth` configure it; HTTPS
  targets use `tlsManagerSettings` and require the configured CA trust
  store to be unveiled. When `report_webhook` is configured, the SMP
  sandbox reveals the same selected trust-store paths used for the
  optional NAMES resolver.
- Link reports are opt-in per server. `smp-server init --yes` now
  requires `--accept-reports on` or `--accept-reports off`. Existing
  configurations without `[WEB] accept_reports` continue accepting
  reports. The control port supports `reports on` and `reports off`
  until restart. Update non-interactive initialization commands and
  service guides accordingly.
- PostgreSQL migration `20261225_operator_reports` adds
  `queue_reports.from_admin`, `queue_reports.webhook_sent`,
  `reported_queues.last_report_id`, the `queue_report_queues` join table,
  a deferrable foreign key and a partial index, and converts existing
  reported-queue rows. Back up the database before a forward migration;
  downgrade reconstructs legacy rows with new IDs. No new extension,
  package or libpq dependency is required.
- The store-log report format adds record tags for operator reports,
  links, removals and webhook delivery while retaining parsing of older
  report records. Older binaries cannot read the new report records;
  back up store logs before an upgrade. Backup retention now removes
  timestamped `.bak` files with both old and `Z`-suffixed names.
- `Names.HttpResolver` additionally exports `authHeader`. There is no
  SMP/XFTP wire protocol, agent API, client protocol or SQLite agent
  migration change.

## Patch and sandbox adaptations

The MQ Cabal file changes only its version line; no dependency, flag,
module list, submodule or native C source changed. The four `cbits`
submodule pins and archive hashes remain unchanged. Keep
`patch-simplexmq_cabal` unchanged, including `-fno-builtin` alongside
`-fwrapv`, the `openbsd ==3.0.*` constraint, `unix`, and the private
worker module.

The local `patch-src_Simplex_Messaging_Server_hs` is regenerated for the
new `extraThreads` placement and installs SIGINT/SIGTERM handlers through
`System.Posix.Signals.installHandler`. `patch-src_Simplex_Messaging_Server_Main_hs`
extends the selected trust-store unveil rule to configured report
webhooks. `patch-tests_CLITests_hs` is rewritten for the new report
tests while keeping SMP/XFTP server starts in fresh child processes with
unprivileged ports and external webhook receiver setup. The other
`patches/mq/main` and mirrored `patches/chat/simplexmq` files apply
exactly. The two patch groups remain identical except for standalone
`patch-cabal_project`.

## Validate a refreshed MQ tree

Compare `sources/mq.tsv` entries below `main/cbits/` with the upstream
Git links and their `simplexmq/cbits/` counterparts in `sources/chat.tsv`.
The GitHub source archives omit submodule contents. A change to a Git
link requires a new archive hash and a review of its build flags.

After [clean replay](building.md#check-the-inputs-without-compiling),
inspect the generated `GitCommit.hs` in each tree and the server
`--version` reports from the authorized build. Compare the standalone
`cabal.project.local` with `mq.project` or `mq.postgresql.project`.
The production profile disables `client_library` to include both servers.
The separate MQ test build enables `slow_servers` for delayed XFTP
responses and uses `sources/xftp-web.lock.json` for the web build.
SMP and XFTP CLI startup tests use fresh processes so the servers'
irreversible confinement cannot restrict the Hspec runner. The batching
tests include both six and 200 subscriptions.

## Native validation requirements

The standalone SQLite profile disables both PostgreSQL flags. The
PostgreSQL profile enables `server_postgres` and retains system SQLCipher
for the agent library. The OpenBSD server sandbox parser for libpq is
compiled only with `dbServerPostgres`. All variants check control
characters in sandbox paths. The optional XFTP worker remains experimental.
Review the [shared IPC and sandbox patches](openbsd-patches.md) and
the [test inventory](test-inventory.md) for the corresponding checks.

Clean patch replay checks source compatibility only. Exercise both
backends, server startup, report opt-in and webhook paths, confinement
and client interoperability on each target before publishing binaries.
