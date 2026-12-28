# Upgrade, roll back or remove a package

The package manager replaces the installed distribution as a unit. A
replacement never converts an existing SQLite Chat profile to PostgreSQL,
transfers server data between storage backends, or recreates deleted service
accounts and configuration. Plan configuration and state handling separately
from the package install.

## Replace the package

1. Close Chat and stop every affected service. Disable or quiesce clients so
   no new messages or uploads arrive during the backup.
2. Save the currently installed package archive, version and build metadata.
   Follow the [backup checklist](../administration/backup-and-restore.md):
   configuration, account ownership and permissions, service state, file
   store, Chat profiles and attachments, store logs and database dumps must be
   recoverable together.
3. Download the new package into its own private directory and review the new
   release notes and configuration defaults. Verify checksums and signatures
   as described in [installation](installation.md). Repeat the checks even
   when replacing the unsigned 2026-12-27 release.
4. For a signed update of the same variant, use `pkg_add -r` in place of both
   `pkg_add` commands in the signed procedure, with `pkg` set to the verified
   package filename:

```ksh
doas pkg_add -n -r "./$pkg" && doas pkg_add -r "./$pkg"
```

[`pkg_add -r`](https://man.openbsd.org/pkg_add.1) replaces the installed
package with the specified package. The two variants own the same paths and
conflict, so replacing `sqlite` with `postgresql` (or the reverse) cannot keep
both. Review the generated manuals and example files under
`/usr/local/share/simplex`; do not overwrite local configuration blindly.

**Check the current ABI.** The package must match the running OpenBSD kernel
and shared libraries. A current snapshot can change libffi, SQLCipher, zstd,
gmp or libpq versions without changing the release number. If `pkg_add` reports
an absent library, check the channel, snapshot and configured package mirror.
Never force an incompatible package or mix stable and current repositories.

5. Read the new configuration keys and defaults. Keep existing credentials,
   fingerprints, private keys and file-store paths unless you intend to
   reinitialize the service. Reinitializing changes server identity and makes
   existing queues or files inaccessible.
6. Start only the services you had enabled. The supplied service scripts pass
   `start --confirm-migrations up`, so unattended starts apply pending forward
   migrations and refuse downgrades. For a manual `start`, review the migration
   prompt and confirm only after taking a database or profile backup. In the
   pinned SMP code, PostgreSQL queue-schema migrations always apply forward at
   startup without prompting, regardless of `--confirm-migrations`; the option
   controls only the message store. See the
   [storage guide](../administration/storage.md) for schema and migration
   names.
7. Verify versions with `pkg_info`, `simplex-chat --version`,
   `smp-server --version` and `xftp-server --version`. Check service health,
   fingerprints, message delivery and file retrieval.

## Forward migrations and rollback limits

Database and store-log formats move forward. A newer binary can migrate an
older schema or log, but the older binary generally cannot read the result.
The packaged services refuse downgrade migrations during unattended starts.
Manual `--confirm-migrations down` exists only for controlled recovery after
verifying a backup and binary compatibility; prefer restoring the matching
pre-upgrade backup instead. In the pinned SMP code, queue-schema migrations
always apply forward at startup and `--confirm-migrations down` does not
enable a queue-schema downgrade.

Examples of forward-only changes include SMP PostgreSQL migration
`20261225_operator_reports` in the current unreleased snapshot and newer SMP
store-log report record types. Older binaries cannot read the new report
records, and downgrade reconstructs legacy report rows with new identifiers.
Some migrations are not reversible at all. Back up before any upgrade and do
not assume that reinstalling an old package over a migrated store is enough.

Chat SQLite migration backups are convenient but not archival. The automatic
`<database>.bak` file in the profile directory is overwritten by later
migrations, and `--disable-backup` removes this copy altogether. Keep an
offline closed copy of both Chat databases, attachments and any SQLCipher key.

## Roll back

Rollback means restoring a consistent set, not only replacing the binary.

1. Stop Chat and all affected services. Disable them if necessary.
2. Restore the previously packaged binary with the same verified procedure and
   matching dependency set. Do not leave a newer package installed around an
   older database or store log.
3. Restore the old configuration, credentials, state directory, store logs,
   SQLite profile files or PostgreSQL database dumps, and the XFTP file store
   from the pre-upgrade backup. Preserve ownership and modes. Restoring only
   part of the set can mix schema, metadata and file identities.
4. For PostgreSQL, stop the service, recreate the database or schema as needed,
   and restore the matching dump with matching client tools. Restore old
   configuration and state together with the database.
5. Start the services, confirm the old version and fingerprint, and test with an
   authorized client. Restoring a backup loses every write made after that
   backup; coordinate with clients before rolling back.

## Remove the package

Close Chat and stop and disable each configured daemon:

```ksh
doas rcctl stop smp_server xftp_server
doas rcctl disable smp_server xftp_server
doas pkg_delete simplex-openbsd
```

[`pkg_delete`](https://man.openbsd.org/pkg_delete.1) leaves Chat profiles,
service accounts, `/etc/simplex`, `/var/simplex`, separate file stores,
PostgreSQL databases and the manually installed package trust key in place.
Review each retained item before decommissioning the host.

**Never use a server's `delete` command for package removal.** The top-level
`delete` command can destroy credentials and configuration files. On the
packaged service paths, the service account cannot remove the configuration
directory from the root-owned `/etc/simplex` parent, so deletion may fail after
destroying credentials and before clearing state under `/var/simplex`. Keep
backups and remove package files through `pkg_delete`, then handle retained
configuration, keys, accounts, stores and databases deliberately.

## Related guides

- [Installation](installation.md)
- [Backup and restore](../administration/backup-and-restore.md)
- [Storage and migrations](../administration/storage.md)
- [Services](../administration/services.md)
- [Troubleshooting](../administration/troubleshooting.md)
