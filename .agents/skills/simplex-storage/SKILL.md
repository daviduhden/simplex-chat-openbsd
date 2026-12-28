---
name: simplex-storage
description: Validate SQLite, SQLCipher, PostgreSQL, migration rules and backend linkage.
---

# Storage

Keep compile-time client selection separate from server storage modes.
Use the backend projects in `sources/` and the services and components
guides.

## Objective

Verify that SQLite/SQLCipher and PostgreSQL variants, Cabal flags,
package lists, overlay inputs and executable linkage follow the documented
rules and that server storage modes, migrations, persistence and recovery
remain correct.

## When to use

Use for changes to storage backends, SQLCipher flags, libpq discovery,
PostgreSQL overlays, migration or schema code, package lists, Cabal
projects, linkage checks, service data ownership, backup or rollback
procedures.

## Prerequisites

- Read [AGENTS.md](../../../AGENTS.md), [SKILLS.md](../../../SKILLS.md)
  and the security invariants.
- Read the [administration services](../../../docs/administration/services.md),
  [architecture components](../../../docs/architecture/components.md),
  [dependencies](../../../docs/building/dependencies.md) and
  [packaging](../../../docs/building/packaging.md) guides.
- Inspect `sources/chat.project`, `sources/mq.project`,
  `sources/chat.postgresql.project`, `sources/mq.postgresql.project`,
  `sources/common.project` and package lists.
- Never compile, boot guests or run native database tests locally.
  Use only disposable isolated data when native tests are authorized.

## Relevant files

- `sources/postgresql.tsv`, `sources/chat.packages`,
  `sources/mq.packages`, `sources/chat.postgresql.packages`,
  `sources/mq.postgresql.packages`.
- `sources/chat.project`, `sources/mq.project`,
  `sources/chat.postgresql.project`, `sources/mq.postgresql.project`.
- `scripts/build.pl`, `scripts/publish.pl`, `scripts/prepare-sources.pl`,
  `scripts/package-openbsd.sh`, `scripts/test-packages.sh`.
- `patches/chat/direct-sqlcipher/`, `patches/mq/direct-sqlcipher/`,
  storage and migration patches, and the administration services guide.

## Procedure

1. Compare Chat and MQ project flags and package lists for both
   backends. Inspect `sources/postgresql.tsv`, direct-sqlcipher flags,
   libpq discovery, migration changes and `dbServerPostgres` guards.
2. Check the three executable linkage rules in `scripts/build.pl` and
   `scripts/publish.pl`. Reject libpq on SQLite. PostgreSQL Chat uses
   libpq without SQLCipher. PostgreSQL servers retain SQLCipher.
3. Review socket hosts, ports, service-file rejection, certificate
   paths and data ownership. Check schema creation, role grants, forward
   migration, backup and rollback. Use only disposable isolated data.
   Hspec helpers can drop roles and databases. Never point them at a
   service cluster or assume the lifecycle cluster is interchangeable.
4. Update storage-related guides, packaging allowlists, skill steps and
   service examples when flags, paths, accounts or migration behavior
   change.

## Restrictions

- Static inspection only on the development host. Never compile, boot
  VMs, enter guests or run native database tests locally.
- Never point tests or helpers at production databases, service
  clusters or live data. Never leave roles, databases or schema
  artifacts behind on shared systems.
- Do not commit, push, dispatch, sign, tag or publish without explicit
  current authorization. Keep credentials, connection strings and keys
  out of logs, docs, tests and commits.
- Preserve backend separation and integrity checks. Never weaken
  linkage rules or drop a storage variant to make a check pass. Use
  parallel subagents with disjoint files and independent security
  review for privilege or data-ownership changes.

## Checks

- Run `perl scripts/check-manifests.pl`, `perl scripts/check-docs.pl`
  when docs or skills change, `STRICT_TOOLS=1 sh scripts/check-static.sh`
  when allowed, and `git diff --check`.
- Replay both profile and backend combinations offline with
  `scripts/prepare-sources.pl` when projects, overlays or patches
  changed.
- For native validation requests, specify both server modes and require
  installation, persistence, reconnect, migration and removal evidence
  from authorized hosts or manual workflows.

## Acceptance criteria

Require both server modes, installation, persistence, reconnect and
removal evidence. A valid plan does not prove runtime linkage. Return
per-binary linkage results and any unverified migration paths. Document
the exact backend flags, executable linkage and data ownership.

## Common failures

- SQLite binaries link libpq, PostgreSQL Chat links SQLCipher, or
  PostgreSQL servers lose SQLCipher contrary to the three rules.
- A project flag or package list is updated only for one profile or
  backend, or the overlay collides with base records.
- Migration, role grant, backup or rollback behavior is assumed from a
  plan without runtime evidence, or tests run against a shared cluster.
- Service guides omit socket, port, certificate path or ownership rules.

## Expected result

Return per-binary linkage results, updated flags and manifests, checks
run, and any unverified migration or native runtime paths. State which
storage modes and backends still need native evidence instead of
claiming linkage from static inspection.
