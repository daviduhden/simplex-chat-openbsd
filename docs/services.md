# Administer SimpleX services on OpenBSD

[Install the package](packaging.md) first. A Chat user can go straight to
[the client guide](simplex-chat.md). The two relays operate independently.
Set up only the ones you plan to run. The commands below assume a fresh
system and an administrator with the necessary `doas` permissions.

| Service | Account and group | Configuration | State | Example TCP port |
| --- | --- | --- | --- | --- |
| [SMP](smp-server.md) | `_simplexsmp` | `/etc/simplex/smp-server/smp-server.ini` | `/var/simplex/smp-server` | 5223 |
| [XFTP](xftp-server.md) | `_simplexxftp` | `/etc/simplex/xftp-server/file-server.ini` | `/var/simplex/xftp-server` | 8443 |

## Service accounts

Check existing names with `id` and `groupinfo` before assigning ownership.
Create the shared parent directories once.

```ksh
doas install -d -o root -g wheel -m 755 /etc/simplex /var/simplex
```

For SMP, create the following account and private directories.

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

Initialize each server once, following the [SMP](smp-server.md) and
[XFTP](xftp-server.md) instructions. **Initialization can empty the
configuration and state directories.** Use the generated INI as the base.
Merge the example settings before first start. Keep edited files owned by
their service account and private keys and password files at mode 0600.
If using PostgreSQL, configure it before starting the services.

## PostgreSQL storage

The `postgresql` package uses PostgreSQL for Chat and offers it as an
option for either relay. Each relay can also run with memory and log
storage. The `sqlite` package has no PostgreSQL backend. Changing a
configuration setting cannot convert existing data. The instructions
below are for **new** databases. For existing store logs, read the
[SMP](smp-server.md#changing-storage) or
[XFTP](xftp-server.md#changing-storage) migration notes first.

### Initialize PostgreSQL and roles

Install `postgresql-client` for libpq. For a local cluster, also install
`postgresql-server` and `postgresql-contrib` from the matching OpenBSD
package repository. Find the installed instructions with
`ls /usr/local/share/doc/pkg-readmes/postgresql-server*` and consult the
[OpenBSD PostgreSQL setup guide](https://github.com/openbsd/ports/blob/master/databases/postgresql/pkg/README-server)
for initialization, limits and major upgrades. Use SCRAM authentication
or deliberately configured local peer authentication. Start PostgreSQL
before database-backed relays and check the boot order with `rcctl ls on`.

Run the applicable blocks in `psql` as a database administrator, beginning
in the maintenance database. The
[`\password` command](https://www.postgresql.org/docs/current/app-psql.html)
prompts for each role's password. Use unique passwords. SimpleX roles
do not need superuser or role administration privileges.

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

SMP and Chat's agent store use `public.digest` from `pgcrypto`. The
pinned XFTP metadata schema does not use this extension. Complete Chat
setup in [the client guide](simplex-chat.md#postgresql-profile).

### Connect servers

The examples assume a socket in `/tmp` on port 5432. Confirm the settings
with `SHOW unix_socket_directories;` and `SHOW port;` in `psql`. Each
server needs a separate [libpq password file](https://www.postgresql.org/docs/current/libpq-pgpass.html)
owned by its service account at mode 0600. The first matching line wins.
For example, the SMP file would contain the following line with the real
password substituted privately. Escape backslashes and colons with a
backslash.

```text
localhost:5432:smp_server_store:smp:REPLACE_WITH_SMP_PASSWORD
```

Use `localhost` in the password file for the default libpq socket
directory. For a nondefault directory, use its absolute path in that
field. Keep the actual socket path in `host`.

In the XFTP file use database `xftp_server_store`, role `xftp` and its own
password. Check authentication as the service user before starting the
daemon. For example, run the following for SMP.

```ksh
doas -u _simplexsmp psql -X -w \
    'host=/tmp port=5432 dbname=smp_server_store user=smp passfile=/etc/simplex/smp-server/pgpass' \
    -c 'SELECT current_user, current_database()'
```

Merge the following into the existing `[STORE_LOG]` section of
`smp-server.ini`. Replace active settings instead of duplicating them.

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
database role in PostgreSQL and omit the passfile. For remote databases,
use a DNS hostname, `sslmode=verify-full` and an explicit `sslrootcert`
path. Verify the [libpq TLS settings](https://www.postgresql.org/docs/current/libpq-ssl.html)
with the server account. Keep passwords out of command arguments and
connection strings. The database server, its administrators and its
backups have access to the data. Protect storage and dumps separately.

## Start and monitor services

After configuring the ports and storage in the individual guides, enable
and start each configured service. On a host running both, use the
following commands.

```ksh
doas rcctl enable smp_server xftp_server
doas rcctl start smp_server xftp_server
doas rcctl check smp_server xftp_server
rcctl get smp_server
rcctl get xftp_server
```

[`rcctl`](https://man.openbsd.org/rcctl.8) uses the supplied service scripts.
Each sets `umask 077`, runs as its own account and passes
`start --confirm-migrations up`. This authorizes forward database
migrations at startup. Review backups **before** restarting after an update.
Use `doas rcctl restart smp_server` or `doas rcctl restart xftp_server`
after editing a configuration. Neither script supports reload.
SMP PostgreSQL migration `20261225_operator_reports` changes report tables
and converts existing report rows; back up the database before a forward
migration and note that downgrade reconstructs legacy rows with new IDs.
New SMP store-log report records are not readable by older binaries.

Inspect the `daemon.info` destination in `/etc/syslog.conf`. Restrict access
to logs and forwarding destinations. SMP can print the queue creation
password as part of its address. Redact credentials, invitations and
addresses from diagnostics. Check the process owner, actual listeners
and a private client exchange. A running process alone cannot verify
message delivery or file retrieval.

### IPv4 and IPv6

Inspect the listening addresses for each configured TCP port. For example,
look for 5223 and 8443 if you used the ports in this guide.

```ksh
netstat -an -f inet -p tcp
netstat -an -f inet6 -p tcp
```

The pinned [MQ TCP listener](https://github.com/simplex-chat/simplexmq/blob/ad705f55510defbded8849c1293cf018285458fb/src/Simplex/Messaging/Transport/Server.hs)
selects one address per bind, preferring IPv4 when both families resolve.
Check each family independently before publishing A or AAAA records.
A certificate name does not restrict listening interfaces. Review firewall
rules and test the advertised endpoints from an authorized client.

### Resource limits and logs

Monitor disk space and inodes with `df -h` and `df -i`. Check memory use,
open descriptors and connection load before changing login class limits
or GHC runtime settings. Review [login.conf(5)](https://man.openbsd.org/login.conf.5)
and the active class with `rcctl get smp_server class` or
`rcctl get xftp_server class`. The optional [login.conf
example](login.conf.example) defines a minimal daemon class with bounded
open-file limits; merge it into the login class configuration or a
`login.conf.d` fragment, rebuild the login database with
`cap_mkdb /etc/login.conf` as described by the manual, and select the
class for the service account before restarting. Keep room for temporary
files, backups and store compaction. A dedicated XFTP filesystem limits
the effect of full disks on other services.

Both services stop cleanly on `SIGINT` and `SIGTERM` (`rcctl stop` and
`rcctl restart`). SMP persists undelivered messages, notification state
and statistics through its shutdown path before closing stores; XFTP
closes metadata and saves statistics before stopping and reaping its
optional worker. Keep the store-log and PostgreSQL settings consistent
while planning upgrades.

The optional daily statistics and the state logs have different purposes.
Never truncate or rotate a store log as a diagnostic log. Inspect file
ownership and the daemon's open handles before arranging rotation for
optional statistics with [newsyslog(8)](https://man.openbsd.org/newsyslog.8).

## Certificates

The base `/usr/bin/openssl` uses LibreSSL. Keep the default Ed25519
algorithm. Record the generated `fingerprint` through a trusted channel
and move `ca.key` to protected offline storage before first start. Retain
`ca.crt`, `server.crt`, `server.key` and the fingerprint on the host.

To renew online credentials, stop the affected service and back up the
configuration. Restore its original `ca.key` temporarily with the correct
owner and mode 0600. Run the corresponding server's `cert` command as its
service user under `umask 077`. Move the CA key offline again, check the
fingerprint against the recorded value and restart. Never reinitialize
a server to renew its online certificate.

## Backups and recovery

1. Close Chat and cleanly stop every affected relay. Quiesce clients
   before taking a coordinated backup. Save the original package, version,
   configuration, account ownership and file permissions.
2. Copy the complete Chat profile and attachment directories, both relay
   configuration and state directories, and the XFTP file store. Keep
   each offline CA key recoverable separately. Protect the backup as
   carefully as the original data.
3. For PostgreSQL, take a [pg_dump](https://www.postgresql.org/docs/current/app-pgdump.html)
   of each database with matching client tools. Account for roles and
   grants separately. Keep the XFTP metadata dump and files together.
4. Test recovery in isolation without exposing a second copy of a live
   identity. Review upstream migration notes and follow the
   [replacement procedure](packaging.md#replace-or-remove).
5. Check service health, fingerprints, message delivery and file
   retrieval after the update. If a format changed, stop the new services
   and restore the matching older package, configuration, databases,
   store logs and files together. Restoring a backup loses later writes.

## Troubleshooting

| Symptom | First checks |
| --- | --- |
| Service exits at startup | Check syslog, directory ownership, listener conflicts and any remaining port 443 in transport or web settings. |
| Database login fails | Test the exact connection as the service user. Check the socket, password file mode, `pg_hba.conf`, role and schema ownership. |
| PostgreSQL startup rejects a store log | Stop and review import requirements. Keep both stores intact until you identify the authoritative copy. |
| Client rejects the server identity | Compare the certificate fingerprint with the original record before accepting a new address. |
| Files cannot be retrieved | Check the configured absolute path, free space, quota, expiration time and matching metadata. |
| Path access fails after startup | Check the exact file, its parent directories and the [sandbox rules](privilege-separation.md). Preserve confinement while diagnosing the failure. |

## OpenBSD sandboxing

Server `start` applies [pledge(2)](https://man.openbsd.org/pledge.2)
and [unveil(2)](https://man.openbsd.org/unveil.2). Keep config, state,
static and file store directories dedicated. Use explicit absolute
paths. A PostgreSQL Unix socket adds the `unix` promise and access to
the selected socket file. TCP alone does not require that promise.
Service files are rejected. Use a direct connection and specify any
TLS and password paths. Avoid logging TLS session keys.

Chat and administrative server commands run outside these daemon policies.
The experimental XFTP file worker remains disabled in the default service.
Review the [privilege separation guide](privilege-separation.md) for
limits and the [validation record](native-validation.md) for evidence.
