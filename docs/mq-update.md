# SimpleXMQ source review for December 26, 2026

The [SimpleXMQ master commit](https://github.com/simplex-chat/simplexmq/commit/2ae51aa7b2f4132ef66e59ea36080b53867cadf6)
at 2026-12-26 16:48:45 UTC declares version `7.2.0.2` in
`simplexmq.cabal`. It replaces [the previous standalone pin](https://github.com/simplex-chat/simplexmq/commit/63690e6cf80a6406a832cc9824009ff0b1067cf1)
at `7.2.0.0`. The new archive has SHA-256
`3357073bd9788c426626209a7ca15289c8df232fdbdfa2e336406a9f5a090ccf`.
Chat independently selects this same revision. See the [Chat source
review](chat-update.md) for its project flags.

## Changes affecting the port

- The upstream Cabal project retains its Git dependencies, bounds and
  November 28 index state. The new
  [libntruprime submodule](https://github.com/simplex-chat/libntruprime/commit/bf8c0b1015e2c1bde7a35c910e32917ed85cbe1f)
  has archive SHA-256
  `00c50098cbbb0d9d8e01a362ce6617834deba4a9a710c1a37136ca8da1b62064`.
  Preserve upstream's `-fwrapv` alongside the local `-fno-builtin`.
  The blst, libbbs and libsecp256k1 pins are unchanged.
- SMP adds queue reports, web middleware and an embedded reports page.
  Resolve all embedded page paths relative to the project. The optional
  `[WEB]` settings `admin_password` and `admin_page_token` each require
  at least 16 characters. The token permits ASCII letters, digits,
  hyphens and underscores.
- PostgreSQL migration `20261220_queue_reports` adds `reported_queues`
  and `queue_reports`. SMP import and export now include report data.
  Back up the database and store logs before migration. Check report
  persistence after a restart on a disposable instance.
- Several IDs and fingerprints now use `ShortByteString`. Preserve the
  upstream conversions in connection logging and TLS test credentials.
  Keep upstream TLS session identifiers to interoperate with unmodified
  peers. The port still aborts incomplete handshakes without waiting
  for graceful TLS shutdown.
- The server version splice receives the full MQ commit from the
  profile's verified source manifest. Invoking Git from an unpacked
  archive could return a parent project's commit or an empty string.
- The local notification tests supply separate client credentials.
  Proxy tests acknowledge messages on the receiving client using
  the asynchronous API. XFTP tests use upstream's storage filename
  helper.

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
backends, server startup, IPC, confinement and client interoperability
on each target before publishing binaries.
