# Run an SMP message relay

SMP stores queues and relays encrypted messages between clients. Use
`man 1 smp-server` for command syntax.
[Install the package](../getting-started/installation.md) and
[prepare the SMP account](services.md#service-accounts) before
initialization. Full INI key reference:
[configuration](configuration.md). Storage formats and migrations:
[storage](storage.md).

## First start

Choose a hostname reachable by your clients. Use empty configuration and state
directories. The following command generates a random queue creation
password, enables the store log and disables the embedded HTTPS listener.
Replace the example hostname.

**Protect the terminal and logs before initialization.** The server can print
the queue creation password in its address during initialization and startup.
Before starting the service, check access to the `daemon.info` logs, rotated
copies and forwarding destinations.

```ksh
doas -u _simplexsmp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/smp-server init --yes --accept-reports off --disable-web -n smp.example.org'
```

`--accept-reports` is present in the current frozen snapshot. Omit it
when initializing the 2026-12-27 package and follow that package's shipped
manual.

1. Record the fingerprint and address securely. Follow the
   [CA key procedure](services.md#certificates). Check the generated
   `/etc/simplex/smp-server/smp-server.ini` as the service account.
2. Merge the [SMP example](../reference/smp-server.ini.example). Replace the
   default `5223,443` with `5223` in `[TRANSPORT]`. Confirm that `https`, `cert`
   and `key` under `[WEB]` are commented out for this setup; `init` does not
   create `web.crt` or `web.key`, so provision them separately before enabling
   embedded HTTPS. The transport and web port settings are independent. The
   `host` field identifies the printed and advertised address; it does not bind
   the listener. Use firewall policy to restrict reachability.
3. Review `[AUTH] create_password` and `new_queues`. Keep the control port and
   optional names resolver disabled unless configured and required. Set
   `[INFORMATION] source_code` to the corresponding source for the actual
   deployed release.
4. Review `[WEB] accept_reports`, `report_confirmation`, report webhook
   settings and the optional admin page credentials (current snapshot; see
   [link reports and webhooks](#link-reports-and-webhooks)). New
   non-interactive initialization requires `--accept-reports on` or
   `--accept-reports off`; interactive initialization prompts for the
   setting. Existing configurations that omit `accept_reports` continue to
   accept reports.
5. Decide on [persistence](#persistence) before starting. Ensure the service
   account can write its state and generated web files.

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

Give authorized clients an address of the form
`smp://FINGERPRINT:PASSWORD@smp.example.org:5223`, using the actual external
port. Verify the fingerprint separately, then
[connect two clients](simplex-chat.md#connect-and-send-a-message) and confirm
delivery in both directions.

## Persistence

The two `[STORE_LOG]` settings `store_queues` and `store_messages` must agree.
Both variants support `memory`. With `enable = on`, the server logs queue
changes in `/var/simplex/smp-server/smp-server-store.log`. Keep
`restore_messages = on` to save undelivered messages on a clean shutdown and
restore them from `smp-server-messages.log`; notification state uses
`smp-server-ntfs.log`. Restored message and notification files are renamed
with a `.bak` suffix, and that `.bak` copy is replaced on a later restore. A
crash can lose in-memory messages. Review expiration settings before promising
retention (`expire_messages_days`, `expire_ntfs_hours`). The legacy journal
message mode (`store_messages = journal`) is removed and unsupported.

Only the PostgreSQL variant accepts `database` for both stores. For a new
database follow the [PostgreSQL guide](services.md#postgresql-storage); fresh
startup expects the configured schema to already exist. With database storage,
`db_store_log = off` is the normal setting. Setting `db_store_log = on` writes
database changes to `smp-server-store.log`, but startup then requires both the
schema and that log file to exist; a leftover log conflicts with database
storage when the setting is off.

**Current frozen snapshot:** migration `20261225_operator_reports` remains
the latest migration and changes the report and reported-queue tables and
converts existing report rows; the current snapshot adds no new SQL
migration or runtime INI option. Downgrade reconstructs legacy rows with
new identifiers. Store logs gain new report record types while older
records remain readable; older binaries cannot read the new report records.
The 2026-12-27 package predates this migration.
In the pinned code, queue-schema migrations always apply forward at startup
without prompting; `--confirm-migrations` controls only the message store and
cannot authorize a queue-schema downgrade. Back up state and configuration
before restarting an updated package, and see [storage](storage.md) for
migration details.

## Changing storage

Stop the service with `doas rcctl stop smp_server`. Preserve the entire state
directory and take a [recoverable backup](backup-and-restore.md).

Use the PostgreSQL variant's binary to inspect the actual options:

```ksh
smp-server database import -h
smp-server database export -h
```

**The `smp-server database` CLI ignores the INI database connection and schema
settings.** It uses its own options and defaults:

- `--database` / `-d`, default `postgresql://smp@/smp_server_store`
- `--schema`, default `smp_server`
- `--pool-size`, default `10`
- `--table queues|messages|all`, default `all`

Pass `--database` and `--schema` explicitly when they differ from the defaults
so the command targets the same schema you will configure in the INI. Verify
the target explicitly and keep passwords in a private passfile.

For a combined import, retain both log files and the enabled store log. The
default `database import` requires the target schema to be **absent**, both
`smp-server-store.log` and `smp-server-messages.log` to exist, and the
importing role to have permission to create the schema in the database. The
importer creates the schema, applies forward migrations, imports services,
queues, reports and messages, and renames both logs with a `.bak` suffix. The
target database needs the `pgcrypto` extension and the importing role needs
permission to create the absent target schema. Precreating a schema is for
fresh startup, not for a combined import.

A successful import renames the logs with `.bak`; check both queue and message
counts before switching both INI fields to `database`. Investigate partial
imports before retrying. The `--table queues` and `--table messages` options
handle separate stages; queue-only import requires the absent schema and queue
log, while message-only import expects an existing schema and message log.
Re-importing messages into a non-empty message table asks for confirmation and
deletes existing messages. `database export` writes logs only when they do not
already exist and refuses to overwrite them. `database delete` only prints the
`psql` command and `DROP SCHEMA ... CASCADE;` statement for an administrator to
review.

## Maintenance

Use `doas rcctl restart smp_server` after configuration changes. For
certificate renewal, follow the [shared procedure](services.md#certificates)
and run `smp-server cert` under the service account. To drain an instance, set
`new_queues = off`, restart and arrange migration of existing contacts.

Avoid the top-level `delete` command. It can destroy the server identity and
credentials and configuration files while failing before clearing state under
`/var/simplex`. Package removal does not require it; use `pkg_delete` as
described in
[upgrading](../getting-started/upgrading.md#remove-the-package).

For a manual instance, set `SMP_SERVER_CFG_PATH` and `SMP_SERVER_LOG_PATH` to
dedicated directories before initialization and keep both variables consistent
for every command. Use `smp-server start` in the foreground only when the
corresponding service is stopped. See the
[protocol specification](https://github.com/simplex-chat/simplexmq/blob/cb8b654e00f924d4b3a9198a0cad84dc0c8ee2f5/protocol/simplex-messaging.md).

## Outbound proxy, Tor and name resolution

The pinned SMP server acts as an SMP proxy and can forward to destination
servers through an optional SOCKS5 proxy. During initialization, `--socks-proxy`
configures an outgoing proxy (default endpoint `localhost:9050`) and
`--own-domains` records domains you operate. These are also available in the
`[PROXY]` section:

| Key | Default | Meaning |
| --- | --- | --- |
| `socks_proxy` | commented `localhost:9050` | SOCKS5 endpoint for forwarded connections |
| `socks_mode` | `onion` | `onion` uses SOCKS only for onion-only destinations; `always` uses it for every destination |
| `host_mode` | `public` | Preferred destination hostname type: `public` or `onion` (onion connects via SOCKS) |
| `required_host_mode` | `off` | Refuse connections when the preferred host type is unavailable |
| `own_server_domains` | empty | Space-separated domain suffixes you operate |
| `client_concurrency` | `500` | Per-client worker limit for proxy commands and name resolution |
| `forward_workers` | `8` | Workers forwarding proxied messages in queue order |

The default-generated configuration comments these values. You may need a
separate SOCKS proxy instance for incoming single-hop requests. The
[configuration guide](configuration.md#smp-server-keys) lists all keys and
sandbox implications.

The optional `[NAMES]` public-name resolver is disabled by default. When
`enable = on`, `resolver_endpoint` is required and must be an absolute `http`
or `https` URL with a host and no embedded userinfo. Authentication uses
`resolver_auth = basic <user>:<password>` or `bearer <token>`. Plain HTTP with
authentication is accepted only when the host is exactly `0.0.0.0`,
`localhost`, `127.0.0.1` or `[::1]`. Timeouts and response limits default to
`3000` ms (range 100-60000) and `16000` bytes (range 1024-16000);
`resolver_concurrency` defaults to `5000`. At startup the server probes the
endpoint and logs failure without refusing to start; requests fail until it is
reachable. The resolver and webhook clients use the trust store described in
[configuration](configuration.md#tls-trust-store-selection).

## Link reports and webhooks

The following report controls are present in the current frozen snapshot.
The 2026-12-27 package predates them; consult its shipped manual and
configuration before relying on these keys.

The optional embedded reports page posts link reports to the operator. Set
`[WEB] accept_reports = off` to hide reporting and refuse new reports while
keeping existing data. If the key is absent, reports are accepted. New
non-interactive `init` requires `--accept-reports on` or `--accept-reports off`.
`report_confirmation` changes the text shown after submission (default
`Thank you for your report.`). With the control port enabled, the user role
can send `reports on` or `reports off` until restart. Admin access uses
`admin_password` or `admin_page_token`; both require at least 16 characters
and the token is limited to letters, digits, `-` and `_`.

Configure `[WEB] report_webhook` and, when needed, `report_webhook_auth`
(`basic <user>:<password>` or `bearer <token>`) to deliver new reports as JSON
POST requests with bounded retry (initial 5 seconds, maximum interval 10
minutes, 10-second request timeout). Setting auth without a webhook is an
error. URLs must be absolute `http` or `https`, include a host and omit
userinfo. Plain HTTP with authentication is accepted only for the exact hosts
`0.0.0.0`, `localhost`, `127.0.0.1` and `[::1]`; use HTTPS for remote
destinations. Both configured HTTP and HTTPS webhooks use the TLS client
environment, so the SMP sandbox unveils the selected CA trust store when
`report_webhook` is configured. The trust store selection matches the NAMES
resolver: nonempty `SSL_CERT_FILE` and `SSL_CERT_DIR` override
`SYSTEM_CERTIFICATE_PATH`, which overrides `/etc/ssl/cert.pem`.

## Related guides

- [OpenBSD services](services.md)
- [Configuration](configuration.md)
- [Storage and migrations](storage.md)
- [Backup and restore](backup-and-restore.md)
- [Troubleshooting](troubleshooting.md)
