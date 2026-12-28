# Run an XFTP file server

XFTP relays encrypted file data. The server stores file contents in a
directory and tracks transfers in a separate metadata store. Consult
`man 1 xftp-server`, [install the package](packaging.md) and
[create the XFTP account and directories](services.md#service-accounts).

## First start

Use empty configuration and state directories. Choose a hostname
reachable by clients and set a quota below the available capacity of
the file store. The following example uses 100 GB.

```ksh
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/xftp-server init -n xftp.example.org --path /var/simplex/xftp-files --quota 100gb'
```

1. Record the fingerprint and [move the CA key offline](services.md#certificates).
   Edit `/etc/simplex/xftp-server/file-server.ini` as the service user.
   Some upstream diagnostics call this program `file-server`. The
   installed executable is `xftp-server`.
2. Merge the [XFTP example](file-server.ini.example). Replace port 443
   with 8443 under `[TRANSPORT]`. Review any optional `[WEB]` listeners.
   Configure firewall access separately. The `host` value affects the
   printed address. Set `[INFORMATION] source_code` to a URL for the
   corresponding source archive of the deployed release, including any
   local modifications.
3. **Review upload access before exposing the listener.** The generated
   configuration permits new uploads without a creation password.
   To restrict uploads, set `[AUTH] create_password` to a unique random
   value. Avoid whitespace, `@`, `:` and `/`. Set `new_files = off` to
   prevent new uploads while allowing existing downloads.
4. Confirm `[FILES] path` and `storage_quota`. Keep this directory private,
   writable by `_simplexxftp` and separate from logs, web files and
   configuration. Review `expire_files_hours` under `[STORE_LOG]`.
   Changes to that retention period apply to newly created files.

```ksh
doas rcctl enable xftp_server
doas rcctl start xftp_server
doas rcctl check xftp_server
```

For restricted uploads, supply the creation password in the client's
address, for example `xftp://FINGERPRINT:PASSWORD@xftp.example.org:8443`.
The printed address can omit the password. Use the actual external
port and confirm the fingerprint independently. Check an upload and a
[download](simplex-chat.md#transfer-a-file) with two authorized clients.

## Changing storage

Both builds support `store_files = memory` with `enable = on` under
`[STORE_LOG]`. This preserves metadata in
`/var/simplex/xftp-server/file-server-store.log`. Keep the configured file
path stable. The metadata alone cannot recover the uploaded data.

Only the PostgreSQL variant accepts `store_files = database`. Prepare
the [database, schema and connection](services.md#postgresql-storage).
For an existing relay, stop it with `doas rcctl stop xftp_server` and
[back up the metadata and file store](services.md#backups-and-recovery)
together. As `_simplexxftp`, review the configured database and run
`xftp-server database import` to transfer metadata from the existing log.
Check the imported file and recipient counts. The importer renames the
old log with a `.bak` suffix. Confirm the result before selecting database
storage and starting the service.

For the reverse operation, `xftp-server database export` writes metadata
to a new store log and refuses to overwrite an existing one. Check the
export before returning to memory mode. Neither command moves file
contents. Test recovery using a known file before admitting new uploads.

## Maintenance

Use `doas rcctl restart xftp_server` after configuration changes.
For [certificate renewal](services.md#certificates), run
`xftp-server cert` under the service account. Avoid the top-level `delete`
command. It can destroy credentials and [fail before clearing
state](privilege-separation.md#process-and-privilege-matrix). The separate
file store remains on disk and requires its matching metadata.

For manual instances set `XFTP_SERVER_CFG_PATH` and `XFTP_SERVER_LOG_PATH`
consistently for every command. The default service uses direct file
access under the `_simplexxftp` sandbox and reveals the configured store
to that process. Keep the store private and separate from configuration
and state as described in the [sandbox policy](sandbox.md). The
experimental split worker additionally requires the canonical, absolute,
owned `0700` store root without symlinks or overlap.

**Experimental split worker.** Set `SIMPLEX_PRIVSEP=1` on a manual `start`
command or service invocation to launch a second `_simplexxftp` process
that owns only the canonical store root. The network process keeps only
the IPC endpoint and receives regular-file descriptors; it never unveils
the store root and cannot fall back to direct access. The worker is
reaped when the server exits cleanly or handles `SIGINT`/`SIGTERM`, and
protocol or setup failures are fatal for the worker while file
operations fail closed until service restart.
Keep the default service definition unchanged while evaluating this
mode. The [architecture](privsep-architecture.md), [IPC](privsep-ipc.md)
and [testing](privsep-testing.md) guides describe the lifecycle and
remaining native validation. See the [XFTP protocol
specification](https://github.com/simplex-chat/simplexmq/blob/ad705f55510defbded8849c1293cf018285458fb/protocol/xftp.md).
