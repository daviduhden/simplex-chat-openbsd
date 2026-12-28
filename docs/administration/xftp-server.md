# Run an XFTP file server

XFTP relays encrypted file data. The server stores file contents in a
directory and tracks transfers in a separate metadata store. Consult
`man 1 xftp-server`,
[install the package](../getting-started/installation.md) and
[create the XFTP account and directories](services.md#service-accounts).
The installed executable is `xftp-server`; its configuration file is
`/etc/simplex/xftp-server/file-server.ini` (with the example
[`file-server.ini.example`](../reference/file-server.ini.example)). Some
upstream diagnostics call this program `file-server`.

## First start

Use empty configuration and state directories. Choose a hostname reachable by
clients and set a quota below the available capacity of the file store. The
following example uses 100 GB.

```ksh
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/xftp-server init -n xftp.example.org --path /var/simplex/xftp-files --quota 100gb'
```

Initialization clears the contents of the configuration and log directories,
including any file store placed inside them. Keep the file store separate as
shown, and review the generated configuration as the service user.

1. Record the fingerprint and [move the CA key offline](services.md#certificates).
   Edit `/etc/simplex/xftp-server/file-server.ini` as the service user. The
   `source_code` value under `[INFORMATION]` should identify the corresponding
   source archive for the deployed release, including local modifications.
2. Merge the [XFTP example](../reference/file-server.ini.example). Replace port
   443 with 8443 under `[TRANSPORT]`. Review any optional `[WEB]` listeners;
   `init` does not create `web.crt` or `web.key`, so provision them separately
   before enabling embedded HTTPS. Configure firewall access separately. The
   `host` value affects only the printed and advertised address; it does not
   bind a listener.
3. **Review upload access before exposing the listener.** The generated
   configuration permits new uploads without a creation password. To restrict
   uploads, set `[AUTH] create_password` to a unique random value. Avoid
   whitespace, `@`, `:` and `/`. Set `new_files = off` to prevent new uploads
   while allowing existing downloads.
4. Confirm `[FILES] path` and `storage_quota`. `init --quota` writes the quota,
   but if `storage_quota` is absent from an existing INI at startup, quota
   enforcement is disabled (effectively unlimited); set an explicit limit below
   available capacity. Keep this directory private, writable by
   `_simplexxftp` and separate from logs, web files and configuration. Review
   `expire_files_hours` under `[STORE_LOG]` (default 48 hours). Changes to that
   retention period apply to newly created files. Supporter or legend
   entitlement lifetimes, if configured, must not be below
   `expire_files_hours`.

```ksh
doas rcctl enable xftp_server
doas rcctl start xftp_server
doas rcctl check xftp_server
```

For restricted uploads, supply the creation password in the client's address,
for example `xftp://FINGERPRINT:PASSWORD@xftp.example.org:8443`. The printed
address can omit the password. Use the actual external port and confirm the
fingerprint independently. Check an upload and a
[download](simplex-chat.md#transfer-a-file) with two authorized clients.

## Persistence and storage changes

Both builds support `store_files = memory` with `enable = on` under
`[STORE_LOG]`. This preserves metadata in
`/var/simplex/xftp-server/file-server-store.log`. Keep the configured file
path stable. The metadata alone cannot recover the uploaded data; file
contents always remain under `[FILES] path` on disk.

Only the PostgreSQL variant accepts `store_files = database`. Prepare the
[database and role](services.md#postgresql-storage). The XFTP metadata schema
does not use `pgcrypto`. For an existing relay, stop it with
`doas rcctl stop xftp_server` and
[back up the metadata and file store](backup-and-restore.md) together. As
`_simplexxftp`, review the configured database and run `xftp-server database
import` to transfer metadata from the existing log. Unlike the SMP database
CLI, both XFTP database commands use the connection and schema configured in
`file-server.ini`. Check the imported file and recipient counts. The importer
renames the old log with a `.bak` suffix. Confirm the result before selecting
database storage and starting the service.

`xftp-server database import` requires `file-server-store.log`. It creates an
absent target schema with forward migrations (the pinned schema migrations are
`20260325_initial` and `20260823_file_expiration`) and refuses a non-empty
target whose `files` table already contains rows, advising a fresh database or
dropping the schema. Because the importer can apply migrations before that
count check, stop the service and back up both metadata and files first.
Re-import is not a merge operation.

For the reverse operation, `xftp-server database export` writes metadata to a
new store log and refuses to overwrite an existing one. Check the export before
returning to memory mode. Neither command moves file contents. Test recovery
using a known file before admitting new uploads. See
[storage](storage.md) for backend and migration details.

## Maintenance

Use `doas rcctl restart xftp_server` after configuration changes. For
[certificate renewal](services.md#certificates), run `xftp-server cert` under
the service account. Avoid the top-level `delete` command. It can destroy
credentials and configuration files and fail before clearing state under
`/var/simplex`; package removal does not require it. The separate file store
remains on disk and requires its matching metadata.

For manual instances set `XFTP_SERVER_CFG_PATH` and `XFTP_SERVER_LOG_PATH`
consistently for every command. The default service accesses the file store
directly under the `_simplexxftp` sandbox and reveals the configured store to
that process. Keep the store private and separate from configuration and state
as described in the [sandbox policy](../security/sandboxing.md).

## Experimental file-store worker

The default packaged service runs direct storage. Its `rc.d` script does not
set `SIMPLEX_PRIVSEP`, so ensure the variable is unset or `0` for normal
operation. `SIMPLEX_PRIVSEP=1` is an experimental opt-in that starts a second
`_simplexxftp` process owning only the store root. Values other than unset,
empty, `0` or `1` reject startup. Once enabled, split mode never falls back to
direct storage.

Before testing split mode:

1. Stop `xftp_server` and take a [coordinated backup](backup-and-restore.md).
2. Use a dedicated store root with an absolute, canonical path and no symlink
   traversal. It must not overlap configuration, log/state, static web,
   certificate or PostgreSQL paths. Check that the existing store log, if any,
   uses the same path.
3. Make the root owned by `_simplexxftp` with no group, other or set-ID bits;
   mode `0700` is recommended. For example:

```ksh
doas chown _simplexxftp:_simplexxftp /var/simplex/xftp-files
doas chmod 700 /var/simplex/xftp-files
stat -f '%Su:%Sg %Lp %N' /var/simplex/xftp-files
```

To evaluate the mode manually, keep the service stopped and run `start` as the
service user with the environment variable set, for example:

```ksh
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; SIMPLEX_PRIVSEP=1 exec /usr/local/bin/xftp-server start --confirm-migrations up'
```

A reviewed service override can set the same variable for a packaged
invocation. Startup rejects invalid, relative, root, symlinked, overlapping or
unsafe store paths. In split mode the network-facing parent keeps only the IPC
endpoint and receives regular-file descriptors over a private socket pair; it
never unveils the store root. The worker runs as `xftp-server: file-worker`
under the same UID. The parent closes and reaps the worker on clean shutdown or
`SIGINT`/`SIGTERM`. Protocol or setup failures are fatal to the worker, and
file operations fail closed until the service is restarted. Confirm both
processes and perform an upload and download test before putting this mode
into service. Native validation of failure paths remains tracked in the
[privilege matrix](../security/privilege-matrix.md) and
[release evidence](../development/release-evidence.md).

## Related guides

- [OpenBSD services](services.md)
- [Configuration](configuration.md)
- [Storage and migrations](storage.md)
- [Backup and restore](backup-and-restore.md)
- [Troubleshooting](troubleshooting.md)
