# Backup and restore

Back up related data as a coordinated set: configuration, credentials and
identity material, service state, databases or profile files, and XFTP file
contents. Restoring one piece after a format change can mix incompatible
schema, metadata and identities. Take backups while Chat is closed and relays
are cleanly stopped (`rcctl stop`), with clients paused, so the files represent
one point in time. Keep backups private with permissions at least as strict as
the live data.

## What to back up

### SMP server

Configuration and identity in `/etc/simplex/smp-server`:

- `smp-server.ini`, `ca.crt`, `server.crt`, `server.key`, `fingerprint` and
  any generated OpenSSL helper files.
- Optional `web.crt` and `web.key` if embedded HTTPS is configured elsewhere.

State and logs in `/var/simplex/smp-server`:

- `smp-server-store.log` (queue, service and report persistence; may have
  timestamped compaction backups).
- `smp-server-messages.log` and `smp-server-ntfs.log` when memory storage
  saves messages or notification state.
- `smp-server-stats.log` (counter state used for restart continuity),
  `smp-server-stats.daily.log` and `smp-server-metrics.txt` (diagnostic
  statistics/metrics), plus generated `www` static content if you want it.

For PostgreSQL storage, dump the database containing schema `smp_server`
(default database `smp_server_store`, role `smp`). Keep the INI, dump and
store directory together. `pgcrypto` is required in that database. The
offline `ca.key` is kept separately as described below.

### XFTP server

Configuration and identity in `/etc/simplex/xftp-server`:

- `file-server.ini`, `ca.crt`, `server.crt`, `server.key`, `fingerprint` and
  generated OpenSSL helper files.
- Optional `web.crt` and `web.key` if configured.

State in `/var/simplex/xftp-server`:

- `file-server-store.log` (file and recipient metadata; may have timestamped
  compaction backups).
- `file-server-stats.log`, `file-server-stats.daily.log` and
  `xftp-server-metrics.txt`, plus generated `www` if desired.

The **file store** at the configured `[FILES] path`, for example
`/var/simplex/xftp-files`, must be backed up with the metadata. It contains
the uploaded file contents. For PostgreSQL storage, dump the database with
schema `xftp_server` (default `xftp_server_store`, role `xftp`). The schema
does not use `pgcrypto`.

### Chat

For a SQLite profile, back up both database files while Chat is closed:
`<prefix>_chat.db` and `<prefix>_agent.db`. The default prefix is
`~/.simplex/simplex_v1`, producing `simplex_v1_chat.db` and
`simplex_v1_agent.db`. Also back up:

- Attachments in `--files-folder` (or other chosen locations), downloads,
  exports and any user-chosen working files you want to retain.
- The SQLCipher database key separately from the encrypted databases. Chat
  does not store a recoverable copy of a forgotten key.

For a PostgreSQL profile, dump the database containing the schema pair from
`--schema-prefix` (default `simplex_v1_chat_schema` and
`simplex_v1_agent_schema`, database default `simplex_v1`). Attachments and
exports remain outside the database and must be backed up separately. The
database requires `pgcrypto`. There is no SQLCipher key in this variant.

### Backup copies and `.bak` retention

Never rely on the `.bak` files produced automatically during migrations and
normal operation:

- Chat SQLite migration creates `<database>.bak` in the profile directory (or
  under `--backup-directory`) and overwrites that single copy on the next
  migration. `--disable-backup` disables it.
- SMP restores `smp-server-messages.log` and `smp-server-ntfs.log` by renaming
  them to `.bak`; `smp-server-stats.log` is also renamed to `.bak` on restore.
  A later restore replaces that `.bak`.
- SMP and XFTP database import rename the source store log to `.bak`, and
  interrupted or failed starts can rename a store log to `.bak`. These names
  are not versioned archives.
- Healthy store-log compaction preserves timestamped backups with its own
  retention policy (newer backups kept, limited older copies, old backups
  pruned), not an operator-controlled backup history.

Copy the live files after stopping services and verify the copy is readable
before deleting or pruning older backups. For PostgreSQL, take dumps in
addition to any filesystem snapshot of the cluster.

## PostgreSQL dump and restore examples

Use matching client tools and an authenticated connection. Run with `umask
077`; dumps contain message content, metadata and possibly password hashes
from role dumps. Stop the relay services first. Example dumps assuming a local
socket in `/tmp` and the password files created in
[services](services.md#postgresql-storage):

```ksh
umask 077
doas -u _simplexsmp pg_dump -Fc --no-owner \
    'host=/tmp port=5432 dbname=smp_server_store user=smp passfile=/etc/simplex/smp-server/pgpass' \
    > smp_server_store.dump
doas -u _simplexxftp pg_dump -Fc --no-owner \
    'host=/tmp port=5432 dbname=xftp_server_store user=xftp passfile=/etc/simplex/xftp-server/pgpass' \
    > xftp_server_store.dump
```

For a Chat profile owned by an ordinary user, run `pg_dump` as that user with
its private password file or peer authentication:

```ksh
umask 077
pg_dump -Fc --no-owner \
    'host=/tmp port=5432 dbname=simplex_v1 user=simplex passfile=/home/alice/.pgpass' \
    > simplex_v1.dump
```

Dump roles, grants and other cluster globals separately with `pg_dumpall
--globals-only` as a database administrator, and protect that file; it is not
included in a per-database custom dump. Keep extension ownership in mind:
`pgcrypto` must be available from `postgresql-contrib`.

To restore, stop the consuming service, create or restore the roles and
database, and load the dump with matching tools. Run these as a database
administrator with an authenticated local connection; the example uses
socket `/tmp` and administrative role `postgres`, so adjust both to the
cluster and authenticate as its administrator:

```ksh
umask 077
/usr/local/bin/createdb -h /tmp -p 5432 -U postgres -O smp smp_server_store
/usr/local/bin/pg_restore --no-owner --role=smp --exit-on-error \
    'host=/tmp port=5432 dbname=smp_server_store user=postgres' \
    smp_server_store.dump
```

If the original database still exists, drop and recreate it (or restore into
a new database and update the connection setting) only after confirming the
old database backup is safe. For roles, restore from the globals dump or
recreate them with `CREATE ROLE` and `\password`; then confirm schema
ownership, extensions, queue/message counts and XFTP file/recipient counts.
`pg_restore --no-owner --role=smp` restores objects as the role owner after
roles and database ownership are set up.

## Coordinated restore procedure

1. Stop Chat and all affected relays. Disable services if they could start
   during recovery. For PostgreSQL, keep the database running only for restore
   operations and ensure `postgresql` is enabled ahead of the relays.
2. Restore roles and databases first (or restore PostgreSQL before starting
   database-backed services). For SQLite, restore both Chat database files.
   Remove newer active store logs that are not part of the restored snapshot;
   keeping a new log next to an old database causes startup conflict errors.
3. Restore configuration and credentials with their original ownership and
   modes. Restore `/etc/simplex/smp-server` and
   `/etc/simplex/xftp-server` from the same snapshot as the state. Ensure
   service directories remain owned by their service accounts at mode 0700
   and secrets at 0600.
4. Restore state directories, store logs, stats continuity files and the
   entire XFTP file store together. For Chat, restore both database files,
   attachments and exports together. Confirm free space and file ownership
   before starting.
5. If the restored data predates the installed package's format, restore the
   matching older package and configuration too. Forward migrations are not
   generally reversible by an older binary; see
   [upgrading](../getting-started/upgrading.md) and [storage](storage.md).
6. Start PostgreSQL (if used), then the relay services, then verify
   fingerprints, message delivery and file retrieval. Start Chat and confirm
   the profile opens; for SQLCipher, enter or supply the matching key. A
   wrong key or a missing `.db` pair should be investigated before making
   changes.

## CA key separation and SQLCipher recovery

The CA private key `ca.key` can issue replacement online certificates while
preserving server identity and existing addresses. It is not needed for normal
serving. After initialization, move `ca.key` offline to protected storage and
do not keep it on the host or in routine backups of online state. Keep a
separate encrypted offline copy in a safe place with documented recovery
access. For renewal, temporarily restore `ca.key` with owner matching the
service account and mode 0600, run the matching `cert` command under `umask
077`, then return the key offline and verify the fingerprint. Never store the
CA key with a backup that untrusted administrators, services or build systems
can read.

For SQLCipher profiles, keep the encryption key separate from the database
backup: a backup containing both defeats encryption at rest. Record how the
key will be recovered if the original host is lost. Restoring the database
without the key cannot recover the profile; supplying an incorrect key fails
to open or prompts again. Do not change the key until a closed copy of both
databases and the old key are stored safely.

## Related guides

- [Storage and migrations](storage.md)
- [Upgrading and rollback](../getting-started/upgrading.md)
- [Services](services.md)
- [Troubleshooting](troubleshooting.md)
