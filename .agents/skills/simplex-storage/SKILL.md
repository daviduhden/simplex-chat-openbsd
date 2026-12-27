---
name: simplex-storage
description: Validate SQLite, SQLCipher, PostgreSQL, migration rules and backend linkage.
---

# Storage

Keep compile-time client selection separate from server storage modes.
Use the backend projects in `sources/` and `docs/services.md`.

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

## Acceptance and common failures

Require both server modes, installation, persistence, reconnect and
removal evidence. A valid plan does not prove runtime linkage. Return
per-binary linkage results and any unverified migration paths.
