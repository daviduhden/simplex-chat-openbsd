# Chat source review for December 28, 2026

The [SimpleX Chat master commit](https://github.com/simplex-chat/simplex-chat/commit/3fd286b2a678121af3bea70f883f9d1da6317560)
at 2026-12-28 19:36:13 UTC declares version `7.2.0.1` in
`simplex-chat.cabal`. It replaces [the previous snapshot](https://github.com/simplex-chat/simplex-chat/commit/92ed3662d6602166cb83943c86fb42907726d404),
which also declared `7.2.0.1`. The new archive has SHA-256
`b8c0daeee20dabfaba1c632d8f83af5d6255e3627f18306dfbc05a9b843a8716`;
the previous archive had SHA-256
`3ea95baefc85ea36534fc5678a0c8405620deea85523a9a5427a6344436e08d0`.

The date in this review is the upstream commit date. The OpenBSD
package date and revision come from `sources/versions.tsv`.

## Dependency and compatibility review

Upstream Chat still pins SimpleXMQ `2ae51aa7b2f4132ef66e59ea36080b53867cadf6`
in its `cabal.project`, but this distribution intentionally pairs the
latest Chat and SimpleXMQ master snapshots. Both `sources/chat.tsv`
(`simplexmq` and `simplexmq/cbits/*`) and `sources/mq.tsv` therefore
use the reviewed [SimpleXMQ master snapshot](mq-update.md):
ad705f55510defbded8849c1293cf018285458fb, version `7.2.2.0`, archive
SHA-256 `b886d4321dc342be394f9b2d3f6cdfcf890841caeb8271718815c69ab1783cc9`.
The local `patch-cabal_project` removes upstream Git source packages, so
the prepared Chat tree resolves its vendored MQ tree from the verified
manifest instead of that older tag. No Chat production dependency,
Cabal flag, bound or Cabal project change was needed.

The `7.2.2.0` MQ server changes do not alter the client modules imported
by Chat. One test fixture change is required: Chat's
`tests/ChatClient.hs` constructs `ServerConfig`, which gained the
`acceptReports :: Bool` field. The local test patch sets
`acceptReports = True`. The `patch-tests_ChatClient_hs`,
`patch-tests_ChatTests_Direct_hs` and `patch-tests_ChatTests_Files_hs`
patches were regenerated for upstream line shifts; all other Chat
patches still apply with zero offset and zero fuzz.

## Changes affecting the port

- Markdown command parsing and the API gain the `edit :: BoolDef` command
  flag for lines beginning `/ '` (without the space) and command flag
  suffixes. Update API consumers that expect the new `"edit"` field.
- Remote encrypted file transfers now use `CryptoFile` and
  `CryptoFileHandle`, including `/store remote file key=... nonce=...
  path` and chunked encrypted sends. Chat's new MQ imports already existed
  in both reviewed MQ snapshots.
- Group-link deletion now takes the per-user contact lock.
- `agent_query_plans.txt` adds plans for command ordering and a
  notification query; no SQL migration or `chat_schema.sql` change is
  included. Verify the SQLite plan comparison on OpenBSD.
- Tests add `testBotEditCommand`, `testXFTPRecordSendLargeText` and new
  encrypted remote-file cases, with new API fixtures. No new runtime
  configuration, storage backend or native library is introduced.

## Refresh both upstreams

On `main`, update the manifests from verified full commits and archive
digests. `scripts/snapshot.pl --refresh` records the latest master for
both projects and uses the latest MQ snapshot for both the standalone
and vendored records; it reports when Chat's own `cabal.project` pin
differs and requires review of that pairing. Save the command output
with the review and compare the changed manifests against the old pins.

If Chat expects another MQ revision or a submodule changed, compare the
pristine `cabal.project`, package bounds, API types, protocol ranges and
migrations against [standalone MQ](mq-update.md). Keep separate records
for the two MQ trees. Review new dependency archives, Hackage revisions,
project flags and the [patch series](openbsd-patches.md) before clean
replay. Preserve the selected commits during subsequent builds. See
[release versioning](release.md) for a date-only update.

The distribution builds MQ as a client library in Chat. The isolated
Chat test project disables `client_library` so its in-process SMP and
XFTP fixtures are available. Compare the resolved production plans
separately from these test-only settings.
