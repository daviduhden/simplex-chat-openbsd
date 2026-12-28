# Administer SimpleX services on OpenBSD

[Install the package](../getting-started/installation.md) first. A Chat user
can go straight to the [Chat guide](simplex-chat.md). The two relays operate
independently, so set up only the ones you plan to run. The commands below
assume a fresh system and an administrator with the necessary `doas`
permissions. Full key reference is in [configuration](configuration.md);
storage and backup procedures are in [storage](storage.md) and
[backup and restore](backup-and-restore.md).

| Service | Account and group | Configuration | State | Example TCP port |
| --- | --- | --- | --- | --- |
| [SMP](smp-server.md) | `_simplexsmp` | `/etc/simplex/smp-server/smp-server.ini` | `/var/simplex/smp-server` | 5223 |
| [XFTP](xftp-server.md) | `_simplexxftp` | `/etc/simplex/xftp-server/file-server.ini` | `/var/simplex/xftp-server` | 8443 |

## Service accounts

Check existing names with `id` and `groupinfo` before assigning ownership.
Create the accounts and shared parent directories once.

```ksh
doas install -d -o root -g wheel -m 755 /etc/simplex /var/simplex
```

For SMP, create the account and private configuration and state directories.

```ksh
doas groupadd _simplexsmp
doas useradd -g _simplexsmp -d /var/empty -s /sbin/nologin _simplexsmp
doas install -d -m 700 -o _simplexsmp -g _simplexsmp \
    /etc/simplex/smp-server /var/simplex/smp-server
```

For XFTP, keep the file store separate from configuration and state.

```ksh
doas groupadd _simplexxftp
doas useradd -g _simplexxftp -d /var/empty -s /sbin/nologin _simplexxftp
doas install -d -m 700 -o _simplexxftp -g _simplexxftp \
    /etc/simplex/xftp-server /var/simplex/xftp-server /var/simplex/xftp-files
```

Initialize each server once, following the [SMP](smp-server.md#first-start)
and [XFTP](xftp-server.md#first-start) instructions. **Initialization can empty
the configuration and state directories.** Use the generated INI as the base
and merge the matching example before first start. Keep edited files owned by
their service account and private keys and password files at mode 0600. If
using PostgreSQL, configure it before starting the services.

## Start and monitor services

After configuring ports and storage in the individual guides, enable and start
each configured service. On a host running both:

```ksh
doas rcctl enable smp_server xftp_server
doas rcctl start smp_server xftp_server
doas rcctl check smp_server xftp_server
rcctl get smp_server
rcctl get xftp_server
```

[`rcctl`](https://man.openbsd.org/rcctl.8) uses the supplied service scripts.
Each sets `umask 077`, runs as its own account and passes
`start --confirm-migrations up`. For XFTP metadata and the SMP message
store, this confirms forward migrations and refuses downgrades. In the
pinned SMP code, PostgreSQL queue-schema migrations always apply forward at
startup without prompting, regardless of the option. Review a
[backup](backup-and-restore.md) **before** restarting after an update; see the
[migration notes](storage.md) for format changes. Use
`doas rcctl restart smp_server` or `doas rcctl restart xftp_server` after
editing a configuration. Neither script supports reload.

Inspect the `daemon.info` destination in `/etc/syslog.conf`. Restrict access
to logs, rotated copies and forwarding destinations. SMP can print the queue
creation password as part of its address. Redact credentials, invitations and
addresses from diagnostics. Check the process owner, actual listeners and a
private client exchange. A running process alone cannot verify message
delivery or file retrieval.

Both services stop cleanly on `SIGINT` and `SIGTERM` (`rcctl stop` and
`rcctl restart`). SMP persists undelivered messages, notification state and
statistics through its shutdown path before closing stores; XFTP closes
metadata and saves statistics before stopping and reaping its optional worker.
A crash can lose in-memory state; see the persistence sections in the component
guides.

## IPv4 and IPv6 listeners

The server `host` setting is printed and advertised only. It does not control
which interfaces bind. Inspect actual listening sockets for each configured
TCP port; for example, look for 5223 and 8443:

```ksh
netstat -an -f inet -p tcp
netstat -an -f inet6 -p tcp
```

The pinned MQ TCP listener binds a wildcard address on one family only and
prefers IPv4 when both families resolve. On an ordinary dual-stack host it
therefore listens on IPv4 only; there is no configuration key to request
IPv6 or bind both families, so IPv6 service requires a reviewed listener
change and is not available in the current package. Inspect the actual
sockets above and publish only addresses that are bound. A certificate name
does not restrict listening interfaces. Review firewall rules and test the
advertised endpoints from an authorized client.

## PostgreSQL storage

The `postgresql` package uses PostgreSQL for Chat and offers it as an option
for either relay. Each relay can also run with memory and log storage. The
`sqlite` package has no PostgreSQL backend. Changing a configuration setting
cannot convert existing data. The instructions below are for **new**
databases. For existing store logs, read the
[SMP](smp-server.md#changing-storage) or
[XFTP](xftp-server.md#persistence-and-storage-changes) migration notes and link
the [storage guide](storage.md) before choosing a migration path.

### Initialize PostgreSQL and roles

Install `postgresql-client` for libpq. For a local cluster, also install
`postgresql-server` and `postgresql-contrib` from the matching OpenBSD package
repository. Find the installed instructions with
`ls /usr/local/share/doc/pkg-readmes/postgresql-server*` and consult the
[OpenBSD PostgreSQL setup guide](https://github.com/openbsd/ports/blob/master/databases/postgresql/pkg/README-server)
for initialization, limits and major upgrades.

Initialize a local cluster as the `_postgresql` user following the package
README, for example in `/var/postgresql/data` with SCRAM authentication or
deliberately configured local peer authentication. Then enable and start the
database **before** enabling the relays:

```ksh
doas rcctl enable postgresql
doas rcctl start postgresql
doas rcctl check postgresql
```

Keep that order on boot: check `rcctl ls on` so `postgresql` starts before
`smp_server` and `xftp_server`. Start PostgreSQL before database-backed relay
operations and before running database import or export commands.

Run the applicable blocks in `psql` as a database administrator, beginning in
the maintenance database. The
[`\password` command](https://www.postgresql.org/docs/current/app-psql.html)
prompts for each role's password. Use unique passwords. SimpleX roles do not
need superuser or role administration privileges.

```sql
CREATE ROLE smp LOGIN;
\password smp
CREATE DATABASE smp_server_store OWNER smp;
\connect smp_server_store
CREATE EXTENSION pgcrypto WITH SCHEMA public;
CREATE SCHEMA smp_server AUTHORIZATION smp;
```

```sql
CREATE ROLE xftp LOGIN;
\password xftp
CREATE DATABASE xftp_server_store OWNER xftp;
\connect xftp_server_store
CREATE SCHEMA xftp_server AUTHORIZATION xftp;
```

```sql
CREATE ROLE simplex LOGIN;
\password simplex
CREATE DATABASE simplex_v1 OWNER simplex;
\connect simplex_v1
CREATE EXTENSION pgcrypto WITH SCHEMA public;
```

SMP and Chat's agent store use `public.digest` from `pgcrypto`. The pinned XFTP
metadata schema does not use this extension. Keep database objects owned by
their service roles. Fresh relay startup expects its configured schema to
exist; combined SMP import and XFTP import create an absent schema themselves
under the conditions described in the component guides. Complete Chat setup in
[the Chat guide](simplex-chat.md#postgresql-profile).

### Connect servers

The examples assume a socket in `/tmp` on port 5432. Confirm the settings with
`SHOW unix_socket_directories;` and `SHOW port;` in `psql`. Each server needs
a separate
[libpq password file](https://www.postgresql.org/docs/current/libpq-pgpass.html)
owned by its service account at mode 0600. Parent directories must remain
private and must not be writable by other users. The first matching line wins.

Create the files with the service account as owner and mode 0600, for example:

```ksh
doas install -o _simplexsmp -g _simplexsmp -m 600 /dev/null \
    /etc/simplex/smp-server/pgpass
doas install -o _simplexxftp -g _simplexxftp -m 600 /dev/null \
    /etc/simplex/xftp-server/pgpass
doas stat -f '%Su:%Sg %Lp %N' \
    /etc/simplex/smp-server/pgpass /etc/simplex/xftp-server/pgpass
```

Write the password line privately, for example for SMP with the real password
substituted. Escape backslashes and colons with a backslash.

```text
localhost:5432:smp_server_store:smp:REPLACE_WITH_SMP_PASSWORD
```

Use `localhost` in the password file for the default libpq socket directory.
For a nondefault directory, use its absolute path in that field. Keep the
actual socket path in `host`. In the XFTP file use database
`xftp_server_store`, role `xftp` and its own password. Check authentication as
the service user before starting the daemon. For example, run the following
for SMP:

```ksh
doas -u _simplexsmp psql -X -w \
    'host=/tmp port=5432 dbname=smp_server_store user=smp passfile=/etc/simplex/smp-server/pgpass' \
    -c 'SELECT current_user, current_database()'
```

For Chat, use a private password file owned by the invoking user at mode 0600
(such as `~/.pgpass` or a custom `PGPASSFILE`) and omit passwords from the
connection string. Chat is not sandboxed, but the relay start paths unveil only
paths named explicitly in `db_connection` or selected libpq environment
variables. Include `passfile=/etc/simplex/.../pgpass` and any TLS paths in the
connection string or environment; implicit home-relative files are not
released to the sandbox.

Merge the following into the existing `[STORE_LOG]` section of
`smp-server.ini`. Replace active settings instead of duplicating them. Keep
`db_connection` and `db_schema` matching any database CLI command you run;
the SMP database CLI does not read these INI values.

```ini
[STORE_LOG]
store_queues = database
store_messages = database
db_connection = host=/tmp port=5432 dbname=smp_server_store user=smp passfile=/etc/simplex/smp-server/pgpass
db_schema = smp_server
db_pool_size = 10
db_store_log = off
```

Use these settings in `file-server.ini`.

```ini
[STORE_LOG]
store_files = database
db_connection = host=/tmp port=5432 dbname=xftp_server_store user=xftp passfile=/etc/simplex/xftp-server/pgpass
db_schema = xftp_server
db_pool_size = 10
db_store_log = off
```

For peer authentication, explicitly map each operating system user to its
database role in PostgreSQL and omit the passfile. For remote databases, use a
DNS hostname, `sslmode=verify-full` and an explicit `sslrootcert` path. Verify
the [libpq TLS settings](https://www.postgresql.org/docs/current/libpq-ssl.html)
with the server account. Keep passwords out of command arguments and connection
strings. The database server, its administrators and its backups have access
to the data. Protect storage and dumps separately. See
[configuration](configuration.md#tls-trust-store-selection) for the trust-store
precedence and sandbox path rules.

## Resource limits and login classes

OpenBSD `rc.subr` selects a login class named after the service script when
that class exists in `/etc/login.conf` or as `/etc/login.conf.d/<service>`,
and otherwise falls back to the `daemon` class. The packaged scripts are
`smp_server` and `xftp_server`, so define classes with those exact names. The
optional [login.conf example](../reference/login.conf.example) defines both
with bounded open-file limits; merge it into `/etc/login.conf` and rebuild the
capability database with `cap_mkdb(8)` as described by
[login.conf(5)](https://man.openbsd.org/login.conf.5), or install matching
fragments `/etc/login.conf.d/smp_server` and `/etc/login.conf.d/xftp_server`.

Check the active class before and after a restart:

```ksh
rcctl get smp_server class
rcctl get xftp_server class
```

`rcctl` reads the class selected by `rc.subr`; there is no `rcctl set ...
class` selection step for the service class. If a class is missing, edit or
add the matching `/etc/login.conf` entry or `/etc/login.conf.d/<service>`
fragment (rebuilding with `cap_mkdb(8)` when editing `/etc/login.conf`), and
restart the service. Selected classes should report `smp_server` and
`xftp_server` after the change.

Monitor disk space and inodes with `df -h` and `df -i`. Check memory use, open
descriptors and connection load before changing limits or GHC runtime settings.
Keep room for temporary files, backups and store compaction. A dedicated XFTP
filesystem limits the effect of full disks on other services.

## Statistics, logs and rotation

The optional statistics and the state logs have different purposes. Use these
exact file names under each service's state directory:

| Service | File | Purpose |
| --- | --- | --- |
| SMP | `smp-server-store.log` | Queue, service and report store log (persistence, not diagnostic) |
| SMP | `smp-server-messages.log` | Saved undelivered messages when `restore_messages` is active |
| SMP | `smp-server-ntfs.log` | Saved notification state |
| SMP | `smp-server-stats.daily.log` | Optional daily CSV statistics when `log_stats = on` |
| SMP | `smp-server-stats.log` | Counter state saved for restart continuity |
| SMP | `smp-server-metrics.txt` | Optional Prometheus metrics when `prometheus_interval` is set |
| XFTP | `file-server-store.log` | File and recipient metadata store log (not diagnostic) |
| XFTP | `file-server-stats.daily.log` | Optional daily CSV statistics when `log_stats = on` |
| XFTP | `file-server-stats.log` | Counter state saved for restart continuity |
| XFTP | `xftp-server-metrics.txt` | Optional Prometheus metrics when `prometheus_interval` is set |

Never truncate, delete or rotate a store log as a diagnostic log. The services
compact store logs during startup and preserve backups with `.bak` or timestamp
suffixes according to their own logic. Message and notification logs are
renamed to `.bak` when restored. The `*.stats.log` counter files are also state
for restart continuity and are renamed to `.bak` when restored, so do not treat
them like ordinary append-only logs. The daily statistics files are append-only
diagnostics and safe to rotate; metrics files are rewritten atomically.

To rotate optional daily statistics, add entries to
[`/etc/newsyslog.conf`](https://man.openbsd.org/newsyslog.conf.5) after
confirming the service account can create the new log file. For example:

```text
# logfilename                                             owner:group                      mode count size when flags
/var/simplex/smp-server/smp-server-stats.daily.log        _simplexsmp:_simplexsmp          640  7     *    24   Z
/var/simplex/xftp-server/file-server-stats.daily.log      _simplexxftp:_simplexxftp        640  7     *    24   Z
```

Inspect file ownership and open handles before arranging rotation with
[newsyslog(8)](https://man.openbsd.org/newsyslog.8). Do not list store logs or
state counter files in rotation entries.

## Certificates

The base `/usr/bin/openssl` uses LibreSSL. Keep the default Ed25519 algorithm;
LibreSSL does not implement ED448, so selecting it rejects startup or
initialization. Record the generated `fingerprint` through a trusted channel
and move `ca.key` to protected offline storage before first start. Retain
`ca.crt`, `server.crt`, `server.key` and the fingerprint on the host. Keep the
CA key outside backups stored on the host and separate from online server keys.

To renew online credentials, stop the affected service and back up the
configuration. Restore its original `ca.key` temporarily with the correct
owner and mode 0600. Run the corresponding server's `cert` command as its
service user under `umask 077`. Move the CA key offline again, check the
fingerprint against the recorded value and restart. Never reinitialize a
server to renew its online certificate; reinitialization changes the identity
and invalidates existing addresses.

## Related guides

- [Configuration and INI reference](configuration.md)
- [Storage, backends and migrations](storage.md)
- [Backup and restore](backup-and-restore.md)
- [Troubleshooting](troubleshooting.md)
- [SMP server](smp-server.md) and [XFTP server](xftp-server.md)
