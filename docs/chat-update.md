# Chat source review for December 26, 2026

The [SimpleX Chat master commit](https://github.com/simplex-chat/simplex-chat/commit/92ed3662d6602166cb83943c86fb42907726d404)
at 2026-12-26 17:15:04 UTC declares version `7.2.0.1` in
`simplex-chat.cabal`. The [previous pin](https://github.com/simplex-chat/simplex-chat/commit/0777fb0d08f1d1f941e0627ecf264905dea097fa)
declared `7.2.0.0`. The new archive has SHA-256
`3ea95baefc85ea36534fc5678a0c8405620deea85523a9a5427a6344436e08d0`.

The date in this review is the upstream commit date. The OpenBSD
package date and revision come from `sources/versions.tsv`.

## Dependency and compatibility review

The only changed Git dependency in Chat's upstream `cabal.project` is
SimpleXMQ. Chat moved from `ab2e289de9d02ca229c26c05df2660c3075819e6`
to [the same commit as the standalone server snapshot](https://github.com/simplex-chat/simplexmq/commit/2ae51aa7b2f4132ef66e59ea36080b53867cadf6).
Both use version `7.2.0.2`, archive SHA-256
`3357073bd9788c426626209a7ca15289c8df232fdbdfa2e336406a9f5a090ccf`.
The two MQ trees therefore have identical upstream modules, API types,
protocols, migrations, storage options and server interfaces. The
`simplexmq >=6.3` dependency accepts this version. No constraint changes
were required. Keep checking Chat's own pin on each update.

The Chat project selects `+client_library -server_postgres` for its MQ
library and `-client_library` for the terminal. The SQLite project uses
system SQLCipher. The PostgreSQL project selects `+client_postgres`
for both packages and uses libpq. Both keep the November 28, 2026
Hackage index state and the GHC 9.14 compatibility pins for cborg,
serialise and, where used, postgresql-simple. The new MQ dependency
on [libntruprime](https://github.com/simplex-chat/libntruprime/commit/bf8c0b1015e2c1bde7a35c910e32917ed85cbe1f)
requires a separate archive under `simplexmq/cbits/libntruprime`.
The other three MQ submodule pins are unchanged.

## Changes affecting the port

- Upstream adds relay channel checks, validates forwarded member IDs
  and received filenames, and exposes the short link of a connection.
  Store queries now read the existing `via_short_link_contact` column.
  Chat updates its query plans without adding a schema migration.
- The terminal lifecycle patch retains the upstream warning for relays
  started without `--own-server-domains`. The upstream
  `--relay-checks-concurrency` setting and relay worker remain in place.
  The controller tracks that worker through shutdown and restart.
- The local Cabal patch removes upstream Git fetches after the manifest
  has captured their pins. Controller, command and subscriber patches
  retain joinable tasks, orderly store cleanup and event ordering.
  The schema patch only adjusts SQLite dump formatting.
- Test patches retain explicit synchronization, store cleanup, timeout
  handling and query plan checks. The test project exercises the broadcast bot
  and the SQLite store service schema dump on OpenBSD.

This source comparison cannot establish native interoperability. Exercise
both database variants with local SMP and XFTP services before distribution.

## Refresh both upstreams

On `main`, use `perl scripts/snapshot.pl --refresh` once at the start of
a new upstream review. This maintenance command changes tracked inputs.
It compares `git ls-remote` with the GitHub API for both official master
branches, checks MQ submodule pins, downloads commit archives, reads
their Cabal versions and computes SHA-256 digests. It records the later
committer timestamp as the source epoch. Save the command output with
the review and compare the changed manifests against the old pins.

If Chat expects another MQ revision or a submodule changed, the command
stops for review. Compare the pristine `cabal.project`, package bounds,
API types, protocol ranges and migrations against [standalone MQ](mq-update.md).
Keep separate records for the two MQ trees. Review new dependency
archives, Hackage revisions, project flags and the [patch series](openbsd-patches.md)
before clean replay. Preserve the selected commits during subsequent
builds. See [release versioning](release.md) for a date-only update.

The distribution builds MQ as a client library in Chat. The isolated
Chat test project disables `client_library` so its in-process SMP and
XFTP fixtures are available. Compare the resolved production plans
separately from these test-only settings.
