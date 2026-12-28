# Storage and migrations

The package variant fixes which storage backends a binary can use. A
configuration change selects among compiled modes but never converts existing
data or transfers it between SQLite and PostgreSQL. Back up configuration,
state, databases and file contents before any migration or package update; see
[backup and restore](backup-and-restore.md). For upgrade sequencing see
[upgrading](../getting-started/upgrading.md).

## Variant and linkage matrix

| Variant | Chat executable | Standalone SMP and XFTP executables |
| --- | --- | --- |
| `sqlite` | SQLite/SQLCipher through `direct-sqlcipher`, no libpq | Memory and store-log storage, SQLCipher linked, no libpq |
| `postgresql` | PostgreSQL through libpq, no SQLCipher | Memory and store-log storage plus optional PostgreSQL; links both libpq and SQLCipher because the server build retains the SQLite agent |

Chat chooses SQLite or PostgreSQL at compile time. The SQLite package links
the OpenBSD system `sqlcipher` library and `/usr/local/include/sqlcipher`
headers; SQLCipher encryption is optional and uses an empty key by default.
The PostgreSQL package links the official `postgresql-client` libpq through
pkg-config. `scripts/build.pl` enforces the linkage split: Chat must not link
both backends, and both server executables must link SQLCipher plus libpq only
in the PostgreSQL variant.

Server store logs and PostgreSQL data are not encrypted by SQLCipher. Keep
store directories at mode 0700, store logs at mode 0600, and protect PostgreSQL
connections, roles and backups separately. SQLCipher protects local Chat
profiles only; exported files, downloads and attachments are not encrypted by
that database key.

### PostgreSQL source overlay

SQLite builds use `sources/<profile>.tsv`, `sources/<profile>.packages` and
`sources/<profile>.project`. PostgreSQL builds additionally overlay
`sources/postgresql.tsv` and select `sources/<profile>.postgresql.packages`
and `sources/<profile>.postgresql.project`. The overlay pins
`postgresql-libpq`, `postgresql-libpq-pkgconfig`, `postgresql-simple` and
`raw-strings-qq`, with pkg-config linkage and include/library paths for
`/usr/local/include/postgresql` and `/usr/local/lib`. Build directories, Cabal
stores and plans stay separate per profile and backend. See
[source manifests](../building/source-manifests.md) and
[architecture](../architecture/overview.md) for the build boundaries.

## Chat storage

### SQLite/SQLCipher profiles

A SQLite profile is a pair of files sharing a prefix: `<prefix>_chat.db` and
`<prefix>_agent.db`. The default prefix is `~/.simplex/simplex_v1`. The default
key is empty (unencrypted). Use `-k`/`--key` with a nonempty key on the first
run and every later run for an encrypted profile; passing a key does not
encrypt an existing empty-key profile. If the key is missing or wrong, Chat
prompts interactively with hidden echo. Losing the key loses the profile.
Command arguments can expose the key in process listings and shell history.
Back up both files closed before changing keys with `/help db` commands.

Chat applies schema migrations at startup. For SQLite:

- `--backup-directory DIR` writes the pre-migration copy to
  `DIR/<database-filename>.bak`.
- The default backup location is the database directory using the same
  `<database-filename>.bak` name. A later migration overwrites that file.
- `--disable-backup` disables the automatic copy.
- `--disable-vacuum` skips the `VACUUM` normally run after migration.
  Migrations vacuum with a file-backed temporary store and retry with the
  default store if needed, so leave temporary space unless disabling.
- `--yes-migrate` confirms forward migrations automatically; it does not
  bypass downgrade handling.

Because `.bak` files are single-generation and overwritten, keep independent
offline backups of both databases and attachments.

### PostgreSQL profiles

Chat PostgreSQL uses one database and two schemas derived from
`--schema-prefix` (default `simplex_v1`):
`simplex_v1_chat_schema` and `simplex_v1_agent_schema`. `-d` takes a libpq
connection string or URI and defaults to
`postgresql://simplex@/simplex_v1`; do not include passwords in it because
Chat prints the connection string at startup. `--pool-size` defaults to `1`.
Without `--create-schema`, both schemas must already exist and belong to the
connecting role; with it, missing schemas are created on the first run. Choose
a distinct schema prefix for each profile and record it with the database
name. The PostgreSQL variant has no SQLCipher encryption and no SQLite
migration backup flags.

Chat's PostgreSQL store requires the `pgcrypto` extension in the database.
`--yes-migrate` applies forward migrations automatically after a backup; there
is no automatic database dump, so use `pg_dump` and review migration prompts.
See the [PostgreSQL setup](services.md#postgresql-storage) and
[Chat guide](simplex-chat.md#postgresql-profile).

## SMP persistence and migrations

### Memory and store-log mode

Both variants support `store_queues = memory` and `store_messages = memory`.
With `[STORE_LOG] enable = on`, queue, service and report changes are appended
to `/var/simplex/smp-server/smp-server-store.log`. With `restore_messages` on,
clean shutdown saves undelivered messages to `smp-server-messages.log` and
notification state to `smp-server-ntfs.log`. Startup restores a pending
message or notification file and renames it with a `.bak` suffix; the next
restore replaces that `.bak`. In-memory state can be lost on a crash. The
legacy journal message mode (`journal`) is removed and rejected. The store log
is a persistence file, not a log to rotate or truncate.

### PostgreSQL mode

Only the PostgreSQL variant supports `store_queues = database` and
`store_messages = database`; both must agree. Fresh startup expects the
configured schema (default `smp_server` in database `smp_server_store`) to
already exist, applies pending migrations at startup, and requires the
`pgcrypto` extension from `postgresql-contrib`. In the pinned SMP code, the
queue store always sets migration confirmation to `up`: queue-schema forward
migrations apply at startup without prompting, even on manual `start`, and
`--confirm-migrations down` cannot authorize a queue-schema downgrade. The
`--confirm-migrations` option controls only the PostgreSQL message store:
manual `start` prompts by default, the service script passes `up` to apply
forward message migrations and refuse downgrades, and `down` permits
message-store downgrades only for controlled recovery after verifying a
backup and binary compatibility.

With database storage, `db_store_log = off` is normal. Enabling it writes
database changes to `smp-server-store.log` but startup requires both the
schema and that log file to exist; with it off, a leftover store log conflicts
with database storage. A present `smp-server-messages.log` or legacy `messages`
journal directory also conflicts with database storage. `--compact-log` on
`start` compacts the queue store log when `db_store_log` is on and errors
otherwise.

**Current unreleased snapshot:** the queue store migrations include
`20261220_queue_reports` and `20261225_operator_reports` (latest). The latter
changes report tables and converts existing report rows; downgrade
reconstructs legacy report rows with new identifiers. New store-log report
record types are not readable by older binaries. The 2026-12-27 package predates
`20261225_operator_reports` and the report opt-in/webhook store-log records.
Validate the deployed package version before relying on these details.

### SMP database import and export

Use `smp-server database import -h` and `smp-server database export -h`. The
SMP database CLI takes its own `--database`, `--schema`, `--pool-size` and
`--table` options (defaults: `postgresql://smp@/smp_server_store`,
`smp_server`, `10`, `all`) and **ignores the INI `db_connection`, `db_schema`
and `db_pool_size` values**. Pass the intended target explicitly and keep
passwords in a private passfile.

- `database import` with default `--table all` requires an **absent** target
  schema and both `smp-server-store.log` and `smp-server-messages.log`. The
  importing role needs permission to create the schema, and the database needs
  `pgcrypto`. The importer creates the schema, applies forward migrations,
  imports services, queues and reports from the store log, imports messages,
  and renames both logs to `.bak`. Check service, queue and message counts.
- `--table queues` requires the absent schema and the store log only; the
  queue store log is compacted and imported, then renamed `.bak`.
- `--table messages` requires an existing schema and message log. If the
  message table already contains messages, import asks for confirmation and
  deletes existing messages before inserting.
- A combined import refuses if the schema already exists. Precreate a schema
  only for fresh startup, not before import. Investigate a partial import
  before retrying.
- `database export` requires the schema to exist and the target log files not
  to exist. It writes queue and message logs (or the selected `--table`) and
  leaves the database schema in place; it does not remove tables.
- `database delete` only prints the `psql` command and
  `DROP SCHEMA ... CASCADE;` statement for review; it does not delete the
  schema itself.

Stop the service, preserve the state directory and take a coordinated backup
before changing storage, and verify counts before switching both INI keys to
`database` (or back to `memory` after export).

## XFTP persistence and migrations

### Memory and store-log mode

Both variants support `store_files = memory` with `[STORE_LOG] enable = on`,
which writes metadata to `/var/simplex/xftp-server/file-server-store.log`.
Uploaded file contents always remain under `[FILES] path`; metadata cannot
recover deleted or missing files. Keep the file path stable. Restored
messages do not exist here, and the store log is not a diagnostic log.

### PostgreSQL metadata mode

Only the PostgreSQL variant supports `store_files = database`. The XFTP schema
(default `xftp_server` in `xftp_server_store`) does not use `pgcrypto`. Pinned
migrations are:

- `20260325_initial`: creates `files` and `recipients` tables and indexes.
- `20260823_file_expiration`: adds nullable `expires_at` and index
  `idx_files_expiry`, with a down migration that drops both.

Fresh startup expects the configured schema to exist and applies pending
migrations; the service script passes `--confirm-migrations up`, which refuses
downgrades. With database metadata, `db_store_log = off` is normal. An
existing `file-server-store.log` conflicts with `store_files = database` when
`db_store_log` is off. Keeping `db_store_log = on` writes metadata changes to
that log. File contents remain on disk in both modes and are never moved by
database commands.

### XFTP database import and export

Unlike the SMP database CLI, `xftp-server database import` and `export` use
the `db_connection` and `db_schema` from `file-server.ini`; they do not accept
`--database` or `--schema` overrides.

- `import` reads `file-server-store.log`. It can create an absent target schema
  and apply forward migrations (`createSchema` plus forward-confirmation). It
  then refuses a target whose `files` table already contains rows, advising a
  fresh database or dropping the schema. Stop the service and back up both
  metadata and files first: migrations may run before the row-count check. On
  success it imports files and recipients, reports counts, and renames the old
  log to `.bak`. It refuses duplicate keys and does not move file contents.
- `export` writes a new `file-server-store.log` and refuses to overwrite an
  existing file. Check the export (file and recipient counts) before switching
  `store_files` back to `memory`. It does not move file contents.

Test recovery using a known file before admitting new uploads, and keep
`file-server-store.log`, metadata dumps and the file store together.

## Migration safety rules

- Forward migrations are the default for services and cannot be undone by
  reinstalling an older package over a migrated store. The packaged scripts
  refuse downgrades; manual downgrade confirmation requires a verified backup
  and binary compatibility. The pinned SMP queue store always applies forward
  migrations automatically, and `--confirm-migrations down` cannot reverse
  queue-schema changes.
- Never restore only one part of a migrated system. Restore the matching old
  package, configuration, store logs, PostgreSQL dumps and XFTP file contents
  together.
- Separate server state from backup destinations. Store logs, database dumps
  and SQLCipher keys have different confidentiality and retention needs.
- Check the exact deployed version. The source tree and current package names
  may describe an unreleased snapshot whose migrations and report features are
  not present in the 2026-12-27 package.

## Related guides

- [Configuration](configuration.md)
- [Backup and restore](backup-and-restore.md)
- [Services and PostgreSQL setup](services.md#postgresql-storage)
- [Upgrading](../getting-started/upgrading.md)
- [Troubleshooting](troubleshooting.md)
