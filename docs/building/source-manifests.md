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
- `sources/chat.tsv` and `sources/mq.tsv` must each include `main`,
  `haskell-openbsd`, `direct-sqlcipher` and `base64-bytestring`. Shared
  destinations other than `main` must have identical digests and URLs in
  both profiles. The PostgreSQL overlay must not collide with a base
  profile record.
- `sources/<profile>[.postgresql].packages` lists local package paths.
  All four package lists include
  `base64-bytestring/base64-bytestring.cabal`. Chat's PostgreSQL list
  omits `direct-sqlcipher` and `sqlcipher-simple`; standalone MQ retains
  them in both backends, and SQLite Chat enables `direct-sqlcipher` with
  `+systemlib`.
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

`sources/versions.tsv` currently records package `20270102`, Chat
`7.2.0.1`, MQ `7.2.2.0`, GHC `9.14.2`, bootstrap GHC `9.10.3`,
cabal-install `3.16.1.0`, stable release `8.0`, source epoch `1798734832`
and `haskell-openbsd` `3.0.0`. `sources/common.project` pins
`index-state: 2026-11-28T00:00:00Z`. See the
[dependencies guide](dependencies.md) for the Haskell model.

## Current pins

| Input | Version | Full commit | Archive SHA-256 |
| --- | --- | --- | --- |
| SimpleX Chat | `7.2.0.1` | `e016808e7f5cab2f2856979b4e67a62f17122d26` | `d045675d44fc2e413e27acd0cae1db7239e16d6d79b070e3c699ec0f1f151127` |
| SimpleXMQ | `7.2.2.0` | `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5` | `f979a7241b3aec1737827c2994e25a597228aa96b1c2d43b70ef81563f750c2c` |
| haskell-openbsd | `3.0.0` | `d081b2444b95a6536bc894b39dd61083e94bf340` | `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb` |
| GHC source | `9.14.2` | release archive | `1cefc8d44479043590e2a1d6d7693f71ba6a77fa99df0e0530717a0fe370c7b4` |
| cabal-install | `3.16.1.0` | `8d1f5a33662be0db0654061fb53fb00e3f4417e0` | `6fad9f249869d461f0a9de553b8c1e7b5b25edb1d00bb238ecc4cff899f9007c` |

Both manifests also pin the updated `direct-sqlcipher` fork at commit
`4cd53db5ffebb43e2431afddd567bb73bf1b4135` with archive SHA-256
`ce218b9152b15fbaccae04fac2478debf2a0cb3b2dd3416ceb0c5b6443075fe6`,
and the new SimpleX `base64-bytestring` fork at commit
`7d4eb383db1ff7876331e8cc568eee199717429f` with archive SHA-256
`5c36b136db2673a452a045bb8333c66cc5bc653a3db0333483ed1232bbaec205`.
All four package lists include the `base64-bytestring` fork. The
`direct-sqlcipher` archive adds `cbits/direct-sqlcipher.c`, which is not
compiled in OpenBSD `+systemlib` builds.

The Chat commit is dated 2026-12-31 16:32:58 UTC; the MQ commit is dated
2026-12-31 16:33:52 UTC. Prior pins were Chat commit
`3fd286b2a678121af3bea70f883f9d1da6317560` with SHA-256
`b8c0daeee20dabfaba1c632d8f83af5d6255e3627f18306dfbc05a9b843a8716`
(also version `7.2.0.1`), and MQ commit
`ad705f55510defbded8849c1293cf018285458fb` at version `7.2.2.0` with
SHA-256 `b886d4321dc342be394f9b2d3f6cdfcf890841caeb8271718815c69ab1783cc9`.
The source epoch `1798734832` is the newer upstream commit time; package
dates and revisions come from `sources/versions.tsv`.

## Intentional latest-snapshot pairing

Chat's upstream `cabal.project` names SimpleXMQ
`26ca36fe8a8c80bcaccad5c917f17d112c5e683b` in a Git source-repository
package. The latest reviewed MQ commit `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5`
differs from that named commit only by a CI workflow PostgreSQL fsync
change, so pairing the latest reviewed Chat and SimpleXMQ master
snapshots remains intentional. Both `sources/chat.tsv` (including
`simplexmq` and `simplexmq/cbits/*`) and `sources/mq.tsv` therefore use
the `cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5` snapshot:

- version `7.2.2.0`;
- archive SHA-256
  `f979a7241b3aec1737827c2994e25a597228aa96b1c2d43b70ef81563f750c2c`.

The local `patch-cabal_project` removes upstream Git source packages,
including the MQ, `direct-sqlcipher` and `base64-bytestring` records, so
the prepared Chat tree resolves its vendored MQ tree from the verified
manifest rather than the older tag. No API or Cabal compatibility change
is needed for the selected MQ revision. The snapshot's updated
`direct-sqlcipher` and new `base64-bytestring` pins are recorded
separately in both manifests and package lists. The four `cbits`
submodule pins and archive hashes remain unchanged.

There is no separate automated check asserting that Chat's `simplexmq`
record equals standalone MQ's `main` record. `scripts/check-manifests.pl`
checks shared metadata and mirrored patches, while `scripts/snapshot.pl
--refresh` writes the same latest MQ archive into both the standalone
`main` record and Chat's `simplexmq` record in one run and warns when
Chat's upstream `cabal.project` names a different tag. Preparation and
build metadata record the two pins independently; review API and
protocol compatibility explicitly after every refresh.

## Chat snapshot compatibility and port changes

The paired MQ snapshot retains the operator-report, webhook and
`20261225_operator_reports` behavior. Its client-facing imports still
match Chat; the local Chat patches adapt to the new builder and
statement-cache interfaces. Upstream now constructs
`acceptReports = True` in `tests/ChatClient.hs`, so the local test patch
no longer adds that field. `patch-tests_ChatClient_hs` and the other
Chat test patches were regenerated for builder conversions, store
cleanup and changed test fixtures; all Chat patches apply with zero
offset and zero fuzz.

Changes affecting the OpenBSD port in the current Chat snapshot:

- SimpleXMQ's `SizedBuilder` encoding changes `smpEncode` and `strEncode`
  to produce builders; byte-returning callers use `smpEncodeBytes` and
  `strEncodeBytes`. Chat and its test patches are adapted to the builder
  API, without a wire protocol version bump.
- SQLite stores support statement caching through
  `DBOpts.cacheStatements` and `DB.Connection.statements`; Chat's
  store patches adapt close/reopen and query collection to the new
  connection records.
- Chat adds batched chat-list and current-member SQL and updates its
  query-plan fixtures. No new SQL migration or `chat_schema.sql` change
  is included. Verify SQLite query-plan expectations on OpenBSD.
- The new SimpleX `base64-bytestring` fork provides `encodeInto` and is
  included in all package lists. The updated `direct-sqlcipher` pin adds
  `cbits/direct-sqlcipher.c`, which is not compiled under OpenBSD
  `+systemlib`.
- No new runtime INI option, storage backend or wire protocol change is
  introduced.

Chat's isolated test project disables `client_library` so its in-process
SMP and XFTP fixtures are available. Compare resolved production plans
separately from these test-only settings.

## MQ snapshot compatibility and port changes

The current SimpleXMQ snapshot retains operator reports, opt-in link
reporting, report webhooks and PostgreSQL migration
`20261225_operator_reports`. It adds no new SQL migration, schema file,
runtime INI option or wire protocol version:

- SMP and string encoding use `SizedBuilder`; `smpEncode` and `strEncode`
  return builders, while byte-oriented callers use `smpEncodeBytes` and
  `strEncodeBytes`. Existing wire encodings are unchanged.
- The Cabal file adds the internal `ntruprime` library with `-fwrapv`
  and Linux `-O3`. The OpenBSD patch keeps `-fno-builtin` alongside
  `-fwrapv` on the main library only, leaving the `ntruprime` library
  flags unchanged.
- SQLite stores add statement caching through `DBOpts.cacheStatements`
  and `DB.Connection.statements`. Local store patches adapt close/reopen
  serialization, closed-state checks, closed-store statement cache
  inspection, savepoint retry behavior and query collection to the new
  connection records.
- Migration backup creation uses `copyFileWithMetadata`, preserving file
  metadata for the `.bak` copy. There are no new SQL migrations or schema
  files.
- The updated `direct-sqlcipher` fork adds `cbits/direct-sqlcipher.c`;
  OpenBSD `+systemlib` builds continue to link system SQLCipher and do
  not compile that C source. The `base64-bytestring` fork supplies
  `encodeInto` and is included in all package lists.

The MQ Cabal file adds the internal `ntruprime` library and its native
flags. Keep `patch-simplexmq_cabal` adding `-fno-builtin` alongside
`-fwrapv` for the main `library` only, and retain the `openbsd ==3.0.*`
constraint, `unix` dependency and private worker module.
`patch-src_Simplex_Messaging_Server_hs` installs SIGINT/SIGTERM handlers
through `System.Posix.Signals.installHandler`, and
`patch-src_Simplex_Messaging_Server_Main_hs` keeps the configured
report-webhook trust-store unveil rule. `patch-tests_CLITests_hs` keeps
the report and webhook tests in fresh child processes with unprivileged
ports and external webhook receiver setup. The other `patches/mq/main`
and mirrored `patches/chat/simplexmq` files apply exactly; the two patch
groups remain identical except for standalone `patch-cabal_project`.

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
