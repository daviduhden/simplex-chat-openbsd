# Source manifests

The `sources/` directory freezes the upstream archives, numbered Cabal
metadata revisions, local package overlays and toolchain inputs. The
distribution intentionally pairs the latest reviewed SimpleX Chat and
SimpleXMQ master snapshots; it does not follow Chat's older MQ tag.

## Manifest schema and invariants

Application manifests (`sources/chat.tsv`, `sources/mq.tsv`,
`sources/postgresql.tsv`) and toolchain manifests (`sources/ghc.tsv`,
`sources/cabal-install.tsv`, `sources/bootstrap.tsv`) use three
tab-separated fields: destination, lowercase SHA-256 digest and pinned
URL. There is no comment or blank-line syntax; every line is validated
strictly.

- Destinations are safe relative paths without `.`/`..`, repeated
  separators or a trailing slash. A nested destination must follow the
  archive destination that created its parent, so overlay records and
  Cabal revisions follow their extracted archive.
- Archive URLs are restricted to GitHub commit tarballs or Hackage
  release tarballs. A `.cabal` destination requires a Hackage
  `revision/<n>.cabal` URL. Toolchain manifests allow the corresponding
  GHC source/testsuite downloads and Hackage bootstrap URLs.
- `sources/chat.tsv` and `sources/mq.tsv` must each include `main` and
  `haskell-openbsd`. Shared destinations other than `main` must have
  identical digests and URLs in both profiles. The PostgreSQL overlay
  must not collide with a base profile record.
- `sources/<profile>[.postgresql].packages` lists local package paths.
  `sources/<profile>[.postgresql].project` holds profile flags and
  project settings; `sources/common.project` holds shared settings and the
  dated index state. `scripts/check-manifests.pl` checks these inputs
  together with `sources/versions.tsv`, `sources/toolchain.tsv`,
  `sources/cabal-install.openbsd.json` and
  `sources/xftp-web.lock.json`.
- `sources/toolchain.tsv` has seven columns for toolchain provenance,
  reference Ports revisions and roles. It is cross-checked against
  `sources/versions.tsv`, `sources/ghc.tsv` and
  `sources/cabal-install.tsv`.
- Bootstrap records under `hadrian/` and `cabal-install/` must form
  tarball and `.cabal` revision pairs. Preparation also compares the full
  Hackage dependency lists, revisions, `src_sha256` and `cabal_sha256`
  against the GHC bootstrap plan and the adapted
  `sources/cabal-install.openbsd.json`; the adapted plan is installed as
  `cabal-install/bootstrap/openbsd.json`.

`sources/versions.tsv` currently records package `20261229`, Chat
`7.2.0.1`, MQ `7.2.2.0`, GHC `9.14.2`, bootstrap GHC `9.10.3`,
cabal-install `3.16.1.0`, stable release `8.0`, source epoch `1798486573`
and `haskell-openbsd` `3.0.0`. `sources/common.project` pins
`index-state: 2026-11-28T00:00:00Z`. See the
[dependencies guide](dependencies.md) for the Haskell model.

## Current pins

| Input | Version | Full commit | Archive SHA-256 |
| --- | --- | --- | --- |
| SimpleX Chat | `7.2.0.1` | `3fd286b2a678121af3bea70f883f9d1da6317560` | `b8c0daeee20dabfaba1c632d8f83af5d6255e3627f18306dfbc05a9b843a8716` |
| SimpleXMQ | `7.2.2.0` | `ad705f55510defbded8849c1293cf018285458fb` | `b886d4321dc342be394f9b2d3f6cdfcf890841caeb8271718815c69ab1783cc9` |
| haskell-openbsd | `3.0.0` | `d081b2444b95a6536bc894b39dd61083e94bf340` | `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb` |
| GHC source | `9.14.2` | release archive | `1cefc8d44479043590e2a1d6d7693f71ba6a77fa99df0e0530717a0fe370c7b4` |
| cabal-install | `3.16.1.0` | `8d1f5a33662be0db0654061fb53fb00e3f4417e0` | `6fad9f249869d461f0a9de553b8c1e7b5b25edb1d00bb238ecc4cff899f9007c` |

The Chat commit is dated 2026-12-28 19:36:13 UTC; the MQ commit is dated
2026-12-28 10:55:17 UTC. Prior pins were Chat commit
`92ed3662d6602166cb83943c86fb42907726d404` with SHA-256
`3ea95baefc85ea36534fc5678a0c8405620deea85523a9a5427a6344436e08d0`
(also version `7.2.0.1`), and MQ commit
`2ae51aa7b2f4132ef66e59ea36080b53867cadf6` at version `7.2.0.2` with
SHA-256 `3357073bd9788c426626209a7ca15289c8df232fdbdfa2e336406a9f5a090ccf`.
The source epoch is the newer upstream commit time; package dates and
revisions come from `sources/versions.tsv`.

## Intentional latest-snapshot pairing

Chat's upstream `cabal.project` still names SimpleXMQ
`2ae51aa7b2f4132ef66e59ea36080b53867cadf6` in a Git source-repository
package. This distribution intentionally pairs the latest reviewed Chat
and SimpleXMQ master snapshots. Both `sources/chat.tsv` (including
`simplexmq` and `simplexmq/cbits/*`) and `sources/mq.tsv` therefore use
the `ad705f55510defbded8849c1293cf018285458fb` snapshot:

- version `7.2.2.0`;
- archive SHA-256
  `b886d4321dc342be394f9b2d3f6cdfcf890841caeb8271718815c69ab1783cc9`.

The local `patch-cabal_project` removes upstream Git source packages, so
the prepared Chat tree resolves its vendored MQ tree from the verified
manifest rather than the older tag. No Chat production dependency, Cabal
flag, bound or Cabal project change was needed for the selected MQ
version. The four `cbits` submodule pins and archive hashes remain
unchanged.

There is no separate automated check asserting that Chat's `simplexmq`
record equals standalone MQ's `main` record. `scripts/check-manifests.pl`
checks shared metadata and mirrored patches, while `scripts/snapshot.pl
--refresh` writes the same latest MQ archive into both the standalone
`main` record and Chat's `simplexmq` record in one run and warns when
Chat's upstream `cabal.project` names a different tag. Preparation and
build metadata record the two pins independently; review API and
protocol compatibility explicitly after every refresh.

## Chat snapshot compatibility and port changes

The `7.2.2.0` MQ server changes do not alter the client modules imported
by Chat. One test fixture change was required: Chat's
`tests/ChatClient.hs` constructs `ServerConfig`, which gained the
`acceptReports :: Bool` field. The local test patch sets
`acceptReports = True`. `patch-tests_ChatClient_hs`,
`patch-tests_ChatTests_Direct_hs` and `patch-tests_ChatTests_Files_hs`
were regenerated for upstream line shifts; all other Chat patches apply
with zero offset and zero fuzz.

Changes affecting the OpenBSD port in the current Chat snapshot:

- Markdown command parsing and the API add the `edit :: BoolDef` command
  flag for lines beginning `/ '` (without the space) and command flag
  suffixes. Update API consumers that expect the new `"edit"` field.
- Remote encrypted file transfers use `CryptoFile` and
  `CryptoFileHandle`, including
  `/store remote file key=... nonce=... path` and chunked encrypted
  sends. Chat's MQ imports already existed in both reviewed MQ snapshots.
- Group-link deletion now takes the per-user contact lock.
- `agent_query_plans.txt` adds plans for command ordering and a
  notification query; no SQL migration or `chat_schema.sql` change is
  included. Verify the SQLite query-plan comparison on OpenBSD.
- Tests add `testBotEditCommand`, `testXFTPRecordSendLargeText` and new
  encrypted remote-file cases with API fixtures. No new runtime
  configuration, storage backend or native library is introduced.

Chat's isolated test project disables `client_library` so its in-process
SMP and XFTP fixtures are available. Compare resolved production plans
separately from these test-only settings.

## MQ snapshot compatibility and port changes

The current SimpleXMQ snapshot expands operator reports and report
webhooks, makes link reporting opt-in, adds a PostgreSQL migration and
extends store-log report records:

- `QueueReport` gains `fromAdmin`; reports and reported queues are linked
  many-to-many with new report actions and admin commands. A persistent
  webhook worker posts JSON updates with bounded size, timeout and retry
  behavior. `[WEB] report_webhook` and `report_webhook_auth` configure
  it; HTTPS targets use `tlsManagerSettings` and require the configured
  CA trust store to be unveiled. When `report_webhook` is configured, the
  SMP sandbox reveals the same selected trust-store paths used for the
  optional NAMES resolver.
- Link reports are opt-in per server. `smp-server init --yes` now
  requires `--accept-reports on` or `--accept-reports off`. Existing
  configurations without `[WEB] accept_reports` continue accepting
  reports. The control port supports `reports on` and `reports off`
  until restart. Update non-interactive initialization commands and
  [service guides](../administration/smp-server.md) accordingly.
- PostgreSQL migration `20261225_operator_reports` adds
  `queue_reports.from_admin`, `queue_reports.webhook_sent`,
  `reported_queues.last_report_id`, the `queue_report_queues` join
  table, a deferrable foreign key and a partial index, and converts
  existing reported-queue rows. Back up the database before a forward
  migration; downgrade reconstructs legacy rows with new IDs. No new
  extension, package or libpq dependency is required.
- The store-log report format adds record tags for operator reports,
  links, removals and webhook delivery while retaining parsing of older
  report records. Older binaries cannot read the new report records; back
  up store logs before an upgrade. Backup retention now removes
  timestamped `.bak` files with both old and `Z`-suffixed names.
- `Names.HttpResolver` additionally exports `authHeader`. There is no
  SMP/XFTP wire protocol, agent API, client protocol or SQLite agent
  migration change.

The MQ Cabal file changes only its version line; no dependency, flag,
module list, submodule or native C source changed. Keep
`patch-simplexmq_cabal` unchanged, including `-fno-builtin` alongside
`-fwrapv`, the `openbsd ==3.0.*` constraint, `unix`, and the private
worker module. `patch-src_Simplex_Messaging_Server_hs` is regenerated for
the new `extraThreads` placement and installs SIGINT/SIGTERM handlers
through `System.Posix.Signals.installHandler`.
`patch-src_Simplex_Messaging_Server_Main_hs` extends the selected
trust-store unveil rule to configured report webhooks.
`patch-tests_CLITests_hs` is rewritten for the new report tests while
keeping SMP/XFTP server starts in fresh child processes with unprivileged
ports and external webhook receiver setup. The other
`patches/mq/main` and mirrored `patches/chat/simplexmq` files apply
exactly; the two patch groups remain identical except for standalone
`patch-cabal_project`.

The production standalone profile disables `client_library` to include
both servers. The separate MQ test build enables `slow_servers` for
delayed XFTP responses and uses `sources/xftp-web.lock.json` for the web
build. SMP and XFTP CLI startup tests use fresh processes so the servers'
irreversible confinement cannot restrict the Hspec runner. Batching tests
include both six and 200 subscriptions. The standalone SQLite profile
disables both PostgreSQL flags; the PostgreSQL profile enables
`server_postgres` and retains system SQLCipher for the agent library.
The OpenBSD server sandbox parser for libpq compiles only with
`dbServerPostgres`. All variants check control characters in sandbox
paths. The optional XFTP worker remains experimental. See the
[patch guide](patches.md) and [testing guide](../development/testing.md).

## Submodule checks

The GitHub source archives omit submodule contents. Both manifests
therefore carry explicit digest-addressed archives for `cbits`:

- `sources/mq.tsv` records `main/cbits/blst`, `main/cbits/libbbs`,
  `main/cbits/libntruprime` and `main/cbits/libsecp256k1`;
- `sources/chat.tsv` records the same repositories under
  `simplexmq/cbits/*`.

`scripts/snapshot.pl --refresh` reads the recursive MQ Git tree, rejects a
truncated tree, extracts every `commit` gitlink under `main/cbits/*`, and
requires the keys and commit hashes to match both local manifest sets
exactly. It does not separately query Chat's upstream tree gitlinks or
compare Chat's `cabal.project` ranges beyond reporting its MQ tag. A
change to an upstream gitlink requires a new archive hash, manifest
update and review of build flags. Compare `sources/mq.tsv` entries below
`main/cbits/` with Chat's `simplexmq/cbits/` entries and the upstream Git
links before accepting a refresh.

## Refresh and date commands

Use `scripts/snapshot.pl` on a clean, synchronized `main` checkout before
reviewing a new snapshot. The script resolves both refs before touching
tracked inputs and never refreshes implicitly during preparation,
compilation or publication.

```sh
perl scripts/snapshot.pl --next
perl scripts/snapshot.pl --date
perl scripts/snapshot.pl --refresh
```

The script accepts exactly one mode:

- `--next` queries remote tags matching the current UTC date,
  `YYYY-MM-DD` with an optional `.N` revision, and prints the next unused
  package version `YYYYMMDD` or `YYYYMMDDpN` without modifying files.
- `--date` requires the current branch to be `main`, calculates that UTC
  date revision, and updates only the `package` line in
  `sources/versions.tsv`. Use it after midnight or to resolve a tag
  collision without refreshing upstream sources.
- `--refresh` requires `main`, resolves each project's `master` with both
  `git ls-remote` and the GitHub API, and rejects inconsistent or
  non-40-hex commit IDs. It downloads the codeload archive for each full
  commit with `curl`, computes SHA-256, reads each Cabal version, checks
  the MQ tree gitlinks, sets the source epoch to the newer commit's
  committer time, updates the package date/revision and both project
  versions, and rewrites only the `main` record for each manifest plus
  Chat's `simplexmq` record from the MQ result. It reports when Chat's
  upstream `cabal.project` names a different MQ tag and requires
  compatibility review. It does not change `haskell-openbsd`, toolchain,
  project overlay or patch files.

Refresh prerequisites are Git on `main`, `gh` authenticated for the REST
API, `curl`, `tar`, Perl with `JSON::PP` and `Time::Piece`, and review of
the changed manifests. The script does not commit or push changes. After
refresh, run:

```sh
perl scripts/check-manifests.pl
STRICT_TOOLS=1 sh scripts/check-static.sh
```

Compare Chat's pristine `cabal.project`, package bounds, API types,
protocol ranges and migrations against standalone MQ, and keep separate
records for the vendored and standalone trees. Save the refresh output
with the review and compare changed manifests with the prior pins.
Then replay both profiles and backends with the
[check procedure](overview.md#check-inputs-without-compiling), review
[patches](patches.md), inspect generated `GitCommit.hs` in each tree and
standalone `cabal.project.local` against `mq.project` or
`mq.postgresql.project`, check server `--version` output from the
authorized build and exercise both backends, startup, report opt-in,
webhooks, confinement and client interoperability on native targets.
Clean replay proves source compatibility only. A date-only update uses
`--date` without refreshing sources. See
[offline builds](offline-builds.md), [reproducibility](reproducibility.md),
[upstream update procedures](../development/upstream-updates.md) and
[the release process](../development/release-process.md).
