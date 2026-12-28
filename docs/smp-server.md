# Run an SMP message relay

SMP stores queues and relays encrypted messages between clients. Use
`man 1 smp-server` for command syntax. [Install the package](packaging.md)
and [prepare the SMP account](services.md#service-accounts) before
initialization.

## First start

Choose a hostname reachable by your clients. Use empty configuration
and state directories. The following command generates a random queue
creation password, enables the store log and disables the embedded HTTPS
listener. Replace the example hostname.

**Protect the terminal and logs before initialization.** The server can
print the queue creation password in its address during initialization
and startup. Before starting the service, check access to the
[`daemon.info` logs](services.md#start-and-monitor-services), rotated
copies and forwarding destinations.

```ksh
doas -u _simplexsmp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/smp-server init --yes --accept-reports off --disable-web -n smp.example.org'
```

1. Record the fingerprint and address securely. Follow the
   [CA key procedure](services.md#certificates). Check the generated
   `/etc/simplex/smp-server/smp-server.ini` as the service account.
2. Merge the [SMP example](smp-server.ini.example). Replace the default
   `5223,443` with `5223` in `[TRANSPORT]`. Confirm that `https`, `cert`
   and `key` under `[WEB]` are commented out for this setup. The transport
   and web port settings are independent. The `host` field identifies
   the advertised address. Use firewall policy to restrict reachability.
3. Review `[AUTH] create_password` and `new_queues`. Keep the control
   port and optional names resolver disabled unless configured and
   required. Set `[INFORMATION] source_code` to the corresponding source
   for the actual deployed release.
4. Review `[WEB] accept_reports`, `report_confirmation`, report webhook
   settings and the optional admin page credentials. The example above
   disables link reports. New non-interactive initialization requires
   `--accept-reports on` or `--accept-reports off`; interactive
   initialization prompts for the setting. Existing configurations that
   omit `accept_reports` continue to accept reports.
5. Decide on [persistence](#persistence) before starting. Ensure the
   service account can write its state and generated web files.

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

Give authorized clients an address of the form
`smp://FINGERPRINT:PASSWORD@smp.example.org:5223`, using the actual
external port. Verify the fingerprint separately,
then [connect two clients](simplex-chat.md#connect-and-send-a-message)
and confirm delivery in both directions.

## Persistence

The two `[STORE_LOG]` settings `store_queues` and `store_messages` must
agree. Both variants support `memory`. With `enable = on`, the server
logs queue changes in `/var/simplex/smp-server/smp-server-store.log`.
Keep `restore_messages = on` to save undelivered messages on a clean
shutdown and restore them from `smp-server-messages.log`. A crash can
lose in-memory messages. Review expiration settings before promising
retention. The legacy journal mode is unsupported.

Only the PostgreSQL variant accepts `database` for both stores.
For a new database follow the [PostgreSQL guide](services.md#postgresql-storage).
Back up state and configuration before restarting an updated package.
Migration `20261225_operator_reports` changes the report and reported-queue
tables and converts existing report rows; downgrade reconstructs legacy rows
with new identifiers. Store logs gain new report record types while older
records remain readable; older binaries cannot read the new report records.

## Changing storage

Stop the service with `doas rcctl stop smp_server`. Preserve the entire
state directory and take a [recoverable backup](services.md#backups-and-recovery).
Use the PostgreSQL binary's `smp-server database import -h` and
`smp-server database export -h` to check the target options. These
commands take their own `--database` and `--schema` arguments. Verify
the target explicitly and keep passwords in a private passfile.

For a combined import, retain both log files and the enabled store log.
The target database needs `pgcrypto` and the importing role needs
permission to create the **absent** target schema. Precreating a schema
is for fresh startup. A successful import renames the logs with a
`.bak` suffix. Check both queue and message counts before switching
both INI fields to `database`. Investigate partial imports before retrying.
The `--table queues` and `--table messages` options handle separate stages.
The `database delete` command prints SQL for an administrator to review.

## Maintenance

Use `doas rcctl restart smp_server` after configuration changes. For
certificate renewal, follow the [shared procedure](services.md#certificates)
and run `smp-server cert` under the service account. To drain an instance,
set `new_queues = off`, restart and arrange migration of existing contacts.
Avoid the top-level `delete` command. It can destroy the server identity
and [fail before clearing state](privilege-separation.md#process-and-privilege-matrix).
Package removal does not require it.

For a manual instance, set `SMP_SERVER_CFG_PATH` and `SMP_SERVER_LOG_PATH`
to dedicated directories before initialization and keep both variables
consistent for every command. Use `smp-server start` in the foreground
only when the corresponding service is stopped. See the
[protocol specification](https://github.com/simplex-chat/simplexmq/blob/ad705f55510defbded8849c1293cf018285458fb/protocol/simplex-messaging.md).

## Link reports and webhooks

The optional embedded reports page posts link reports to the operator.
Set `[WEB] accept_reports = off` to hide reporting and refuse new reports
while keeping existing data. `report_confirmation` changes the message
shown after submission. With the control port enabled, the user role can
send `reports on` or `reports off` until restart. Admin access uses
`admin_password` or `admin_page_token`; both require at least 16
characters and the token is limited to letters, digits, `-` and `_`.

Configure `[WEB] report_webhook` and, when needed, `report_webhook_auth`
(`basic user:password` or `bearer token`) to deliver new reports as JSON
POST requests with bounded retry and response handling. Plain HTTP with
authentication is accepted only for loopback hosts; use HTTPS for remote
destinations. Both configured HTTP and HTTPS webhooks use the TLS client
environment, so the SMP sandbox unveils the selected CA trust store when
`report_webhook` is configured. The trust store selection matches the
NAMES resolver: nonempty `SSL_CERT_FILE` and `SSL_CERT_DIR` override
`SYSTEM_CERTIFICATE_PATH`, which overrides `/etc/ssl/cert.pem`.
