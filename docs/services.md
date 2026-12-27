# Installation and services on OpenBSD

Choose an artifact built for your system's architecture, channel, and storage
backend. The `sqlite` variant provides Chat with SQLite/SQLCipher storage and
servers with memory and store-log storage only. The `postgresql` variant
provides Chat with PostgreSQL storage and adds optional PostgreSQL storage to
the servers. For -current, also compare the snapshot and library versions in
`share/simplex/build-info.txt` and the `*.ldd` reports. Verify the SHA-256
manifest using the procedure in the [README](../README.md).

A PostgreSQL artifact requires the `postgresql-client` package for `libpq`.
Install the official package matching the OpenBSD release, including with
`-Dsnap` on -current. Building the PostgreSQL artifact also requires the
`sqlcipher` package because the upstream standalone agent library retains its
SQLCipher dependency; inspect the `*.ldd` reports for the actual runtime
libraries. To run a local PostgreSQL server, also install
`postgresql-server` and, when using the SMP or Chat PostgreSQL schemas,
`postgresql-contrib` for the `pgcrypto` extension. The pinned XFTP file
metadata schema does not call `pgcrypto`; the SMP queue schema and the Chat
agent schema use `public.digest` and require the extension to be created in
those databases by an administrator. Do not mix binaries from different
backend or channel directories on the same system without updating their
configuration and service files together.

## Install in a user-owned directory

Extract the binary tarball into a new directory. Add its `bin` directory
to `PATH` and its `man` directory to `MANPATH`. Use `start` to run a
server in the foreground. Set its configuration and state paths before
running `init` and reuse them for subsequent commands.

```ksh
umask 077
export SMP_SERVER_CFG_PATH="$HOME/.config/simplex/smp"
export SMP_SERVER_LOG_PATH="$HOME/.local/state/simplex/smp"
smp-server init -n smp.example.org
# Edit the generated smp-server.ini before starting.
smp-server start
```

For XFTP, set `XFTP_SERVER_CFG_PATH` and `XFTP_SERVER_LOG_PATH` to
directories separate from SMP. Create the file store outside the
configuration and log directories before starting the server. Set its
path and quota with `xftp-server init --path ... --quota ...`. Keep the
configured file store path stable across restarts. If you configure a
custom `[WEB] static_path` outside the configuration or state directories,
ensure its parent directory exists and is writable; the `start` path
creates the static directory if needed and resolves and allows those paths
at startup. The certificate and key files must already exist. For Chat,
set `umask 077` before opening or initializing a profile. Protect export,
download, and backup directories as well. Choose a private Chat
`--temp-folder` on the same filesystem as downloads. The client renames
completed XFTP files into place and a rename across mounts can fail.

## Install on the system

From the extracted binary tarball, install the files as an administrator.

```ksh
doas install -m 755 bin/simplex-chat bin/smp-server bin/xftp-server /usr/local/bin/
doas install -d -m 755 /usr/local/man/man1
doas install -m 644 man/man1/*.1 /usr/local/man/man1/
doas install -m 755 rc.d/smp_server rc.d/xftp_server /etc/rc.d/
```

For a first installation, create separate accounts and groups. If a name
already exists, check what uses it before assigning it any directories.

```ksh
doas groupadd _simplexsmp
doas groupadd _simplexxftp
doas useradd -g _simplexsmp -d /var/empty -s /sbin/nologin _simplexsmp
doas useradd -g _simplexxftp -d /var/empty -s /sbin/nologin _simplexxftp
doas install -d -m 755 /etc/simplex /var/simplex
doas install -d -m 700 -o _simplexsmp -g _simplexsmp \
    /etc/simplex/smp-server /var/simplex/smp-server
doas install -d -m 700 -o _simplexxftp -g _simplexxftp \
    /etc/simplex/xftp-server /var/simplex/xftp-server /var/simplex/xftp-files
```

Initialize each instance once as its service account. Replace the example
hostnames. Keep addresses that contain a queue or file creation password
private.

```ksh
doas -u _simplexsmp /bin/ksh -c 'umask 077; exec /usr/local/bin/smp-server init -n smp.example.org'
doas -u _simplexxftp /bin/ksh -c 'umask 077; exec /usr/local/bin/xftp-server init -n xftp.example.org --path /var/simplex/xftp-files --quota 100gb'
```

Configure unprivileged ports before starting the services. In
`/etc/simplex/smp-server/smp-server.ini`, set `port = 5223` in
`[TRANSPORT]`. In `/etc/simplex/xftp-server/file-server.ini`, set
`port = 8443` in the same section. If you enable optional web serving,
check the listener ports in `[WEB]` as well. Publish client addresses
with the actual external ports and verify both server fingerprints. If
you need external port 443, you can redirect TCP to an unprivileged port
using PF and keep SimpleX TLS termination on the server.

After initialization, keep the CA private key offline. Keep the CA
certificate and online TLS credentials on the host. Restrict private keys
to mode 0600 and keep configuration and state outside shared directories.
To renew a certificate, make the CA key temporarily available for the
installed version's `cert` procedure and remove it again afterward. The
`cert` procedure is an administrative command and is not run under the
daemon sandbox because it invokes the base-system `openssl`.

```ksh
doas rcctl enable smp_server xftp_server
doas rcctl start smp_server xftp_server
doas rcctl check smp_server xftp_server
```

Use `rcctl restart` after a configuration change. The service scripts
send standard error and standard output to syslog with priority
`daemon.info`; state files and optional statistics or metrics logs remain
in the configured state directory. Set per-service file descriptor and
process limits through the appropriate login class after measuring each
service. Keep the configured idle and transfer timeouts enabled. Set the
XFTP quota against available disk space and leave room for incomplete
transfers, metadata, and logs. A separate file system for the XFTP store
limits the effect of running out of space on SMP and the rest of the
system. Monitor inodes, memory, descriptors, and log growth as well.
Check each log format before rotating or truncating it. Stop the service
cleanly before rotating any state log that it keeps open.

## Resource limits, RTS options, and log rotation

The service accounts should run under a measured login class rather than the
default login class when serving public traffic. A starting point for a small
1 vCPU / 1 GB host is a login class whose `datasize-cur` and `openfiles-cur`
limits cover the selected RTS heap and connection count; verify the actual
peak before tightening. Add a class to `/etc/login.conf`, rebuild the login
database with `cap_mkdb /etc/login.conf`, and assign it to each service account
with `usermod -L` (or the equivalent account procedure for the target
channel). For example:

```text
simplexsmp|SimpleX SMP relay:        :datasize-cur=768M:datasize-max=768M:        :openfiles-cur=1024:openfiles-max=4096:        :maxproc-cur=256:maxproc-max=512:

simplexxftp|SimpleX XFTP relay:        :datasize-cur=768M:datasize-max=768M:        :openfiles-cur=4096:openfiles-max=8192:        :maxproc-cur=512:maxproc-max=1024:
```

The GHC runtime is compiled with the threaded RTS. Use `+RTS ... -RTS` in the
service command only after measuring the workload:

- Small guest (1 vCPU, 1 GB): start with `-N1 -A4m` to keep one capability and
  a modest nursery, then check RSS, GC pauses, descriptor counts, and XFTP
  transfer concurrency. A larger nursery reduces GC frequency but consumes
  memory; do not raise heap limits beyond the login-class datasize bound.
- Larger guest (2 or more vCPUs, several GB): start with `-N2 -A8m` and scale
  `-N` only after confirming CPU parallelism and memory headroom. The servers
  keep bounded network and transfer queues; keep upstream connection,
  expiration, and quota settings enabled and monitor the logs before changing
  them.

The supplied `rc.d` scripts log through syslog at `daemon.info`. If optional
file logs are enabled, rotate them with `newsyslog(8)` only after checking the
format and stopping a service if it holds the file open; state/store logs must
not be truncated while a server is running. A typical newsyslog entry for an
optional SMP statistics file is shown below; verify the path and owner against
the actual INI configuration before use:

```text
/var/simplex/smp-server/smp-server-stats.log _simplexsmp:_simplexsmp 640 7 1000 * Z
```

Monitor disk usage, inodes, descriptors, RSS, and log growth. Keep the XFTP
file store on a separate filesystem when possible and leave headroom for
incomplete transfers and metadata. Stop the service cleanly before upgrading
or rotating any state log it keeps open.

## PostgreSQL storage

The PostgreSQL variant lets Chat store its chat and agent databases in
PostgreSQL instead of SQLCipher files. The standalone SMP and XFTP servers in
that variant keep memory and store-log storage and can select PostgreSQL for
file metadata storage with `store_files = database`. SMP PostgreSQL
queue/message storage requires both
`store_queues = database` and `store_messages = database` together; upstream
rejects mixing database storage with memory or journal storage. The sandbox
selects PostgreSQL socket/TLS paths when either `store_queues` or
`store_messages` is set to `database`, so even a mixed configuration that
upstream rejects later receives only the narrow PostgreSQL path allowlist.
The `sqlite` variant rejects PostgreSQL storage settings; install the
`postgresql` variant to use them.

### Initialize PostgreSQL and roles

Follow the OpenBSD `postgresql-server` package readme to initialize
`/var/postgresql/data` with `scram-sha-256` authentication, enable and start
the `postgresql` service, and tune the kernel semaphore and login class limits
if needed. Do not use the `postgres` superuser for SimpleX services or Chat.
Create a separate login role and database for each service or client, and keep
the role's password private and percent-encoded in connection URIs.

On the OpenBSD package defaults, a local connection with no host uses the
Unix-domain socket in `/tmp`, for example `/tmp/.s.PGSQL.5432`. If the server
uses another directory in `unix_socket_directories`, use that directory in the
connection string host or query parameter. Keep the directory accessible to
the service account and point the server sandbox at the exact socket path by
using the configured host and port in `db_connection`; the server does not
reveal the whole socket directory.

Create the roles, databases, and empty schemas as the database administrator
before the first service start; do not rely on the server role for extension
creation. The default schemas can also be changed in each server's
configuration. The SMP server schema functions require the `pgcrypto`
extension from `postgresql-contrib`; the pinned XFTP schema does not use it,
while the Chat agent schema uses `public.digest` and should also have it
installed in the Chat database.

```sql
CREATE ROLE smp LOGIN PASSWORD 'replace-me';
CREATE DATABASE smp_server_store OWNER smp;
\connect smp_server_store
CREATE EXTENSION pgcrypto;
CREATE SCHEMA smp_server AUTHORIZATION smp;

CREATE ROLE xftp LOGIN PASSWORD 'replace-me';
CREATE DATABASE xftp_server_store OWNER xftp;
\connect xftp_server_store
CREATE SCHEMA xftp_server AUTHORIZATION xftp;

CREATE ROLE simplex LOGIN PASSWORD 'replace-me';
CREATE DATABASE simplex_v1 OWNER simplex;
\connect simplex_v1
CREATE EXTENSION pgcrypto;
```

Grant only the privileges each role needs. Do not grant superuser or
`CREATEROLE` to a SimpleX role. The service accounts `_simplexsmp` and
`_simplexxftp` are OpenBSD accounts; they authenticate to PostgreSQL with the
database role named in `db_connection`.

### Connect servers

Configure the PostgreSQL storage mode and connection in each server's INI
file. The generated files document the keys and defaults. Keep the
configuration directory mode 0700 and the INI file mode 0600 because it can
contain a database password. Use an explicit `db_connection` rather than
libpq service files under the sandbox; service files (`service=` or
`PGSERVICE`) are rejected when the sandboxed `start` command runs.

```ini
# smp-server.ini
[STORE_LOG]
store_queues = database
store_messages = database
db_connection = host=/tmp port=5432 dbname=smp_server_store user=smp passfile=/etc/simplex/smp-server/pgpass
db_schema = smp_server
db_pool_size = 10
# db_store_log = off
```

```ini
# file-server.ini
[STORE_LOG]
store_files = database
db_connection = host=/tmp port=5432 dbname=xftp_server_store user=xftp passfile=/etc/simplex/xftp-server/pgpass
db_schema = xftp_server
db_pool_size = 10
# db_store_log = off
```

The example connection strings use the local Unix-domain socket in `/tmp` and
a mode-0600 libpq password file owned by the service account. A local
`peer`/trust rule can omit the password only if the PostgreSQL cluster's
`pg_hba.conf` is intentionally configured for that socket policy; under
`scram-sha-256` provide a password directly or through `passfile` (avoid
putting passwords in commands or logs). The sandboxed server is allowed to
read only the configured passfile path. For a local TCP connection use a host
such as `127.0.0.1:5432` in the URI or keyword connection string; using a
TCP host does not request the `unix` promise. For a remote PostgreSQL server,
enable TLS in PostgreSQL, set `sslmode=verify-full`, and supply
`sslrootcert=/etc/ssl/cert.pem` or the application CA file, plus `sslcert` and
`sslkey` if client certificate authentication is configured. Percent-encode
special characters in URI user/password values.

The server schema migrations are applied by the server. For unattended
service starts the provided `rc.d` scripts pass `--confirm-migrations up`,
which applies forward migrations and refuses downgrades. Stop the service and
back up the database before installing an update that may contain migrations.
The `smp-server database import|export|delete` and
`xftp-server database import|export` administrative commands are not
sandboxed and retain libpq's normal environment and service-file handling.
The SMP `database delete` subcommand prints a `psql` command and a
`DROP SCHEMA ... CASCADE` statement for manual execution. The import and
export commands require the corresponding server configuration and, for
imports, the existing store logs. Use subcommand `-h` for the exact table and
connection options. Keep `db_store_log = off` for the normal database mode
unless an append-only mirror log is intentionally required; a conflicting
store log file must be migrated with the database commands before enabling
database mode.

### Connect Chat

The PostgreSQL Chat binary uses `-d`/`--database` for a libpq connection string
or URI instead of a SQLite file prefix. The default connection string is
`postgresql://simplex@/simplex_v1`, which uses the default local socket, the
`simplex` role, and database `simplex_v1`. The default schema prefix is
`simplex_v1`, producing schemas `simplex_v1_chat_schema` and
`simplex_v1_agent_schema`. `--pool-size` defaults to 1.

Create the schemas on first use with `--create-schema`, or pre-create both
schemas owned by the Chat role and omit it afterward. Chat migrations run when
the schemas are initialized or when confirmed. Close Chat and take a database
dump before upgrading; after verifying the backup, use `--yes-migrate` to
confirm forward migrations in a non-interactive run.

```ksh
simplex-chat --database 'postgresql://simplex@/simplex_v1' \
    --schema-prefix simplex_v1 --create-schema
```

The PostgreSQL Chat build links `libpq` and does not provide SQLCipher
encryption at rest. Protect the database with PostgreSQL role permissions,
SCRAM authentication, TLS for non-local connections, host access controls, and
disk or volume encryption as appropriate. Database administrators and backups
can read stored chat metadata. For local socket connections, file-system
permissions on the socket directory and the database data directory protect
the channel; do not expose the PostgreSQL data directory to the SimpleX
service account or add it to a sandbox allowlist. Chat itself is not sandboxed
and can read the user's selected profile, export, download, backup, preview,
and PostgreSQL TLS or password files.

### Migrations, backups, and upgrades

Back up each PostgreSQL database with `pg_dump` or `pg_dumpall` from the
matching `postgresql-client` package while the services or Chat are stopped.
Keep copies of the server configuration directories and offline certificate
keys, and of Chat's local files and export directories, with the dump. Test
restoring the dump before starting a new binary. Chart a rollback path that
restores the database dump together with the previous binary and
configuration if a schema migration or server version is incompatible.
Deleting a SimpleX configuration with `delete`, uninstalling a service, or
upgrading an artifact does not drop PostgreSQL databases or schemas; remove
those separately only after confirming a backup is retained.

## OpenBSD sandboxing

The server `start` commands apply `pledge(2)` and `unveil(2)` on OpenBSD.
They allow only the configuration and state directories, the XFTP file
store, configured web static and TLS paths, the random devices used by the
cryptographic library, the resolver and time zone files
(`/etc/resolv.conf`, `/etc/hosts`, `/etc/services`, `/etc/protocols`, and
`/etc/localtime`) read-only, and the system CA file when the `[NAMES]`
resolver is enabled. They lock the `unveil` list before opening listeners,
stores, or credentials, drop the temporary `unveil` promise, and continue with
`stdio rpath wpath cpath inet dns`.

In the `postgresql` variant with database storage configured, the policy also
requests the `unix` promise and parses `db_connection` (URI or keyword form)
to allow only the configured Unix-domain socket file with `w` permission.
For Unix-domain socket connections, `w` allows `connect(2)` to the AF_UNIX
socket. Explicitly configured PostgreSQL TLS files (`sslrootcert`, `sslcert`,
`sslkey`, `sslcrl`, and `sslcrldir`) and `passfile`/`PGPASSFILE` are revealed
for read; `sslkeylogfile` is revealed for read/write/create. PostgreSQL
environment variables such as `PGHOST`, `PGPORT`, `PGSSLROOTCERT`, `PGPASSFILE`,
and `SSL_CERT_FILE`/`SSL_CERT_DIR` are honored by the path parser when present.
`sslrootcert=system` reveals
`/etc/ssl/cert.pem` and any configured `SSL_CERT_FILE` or `SSL_CERT_DIR`
locations. libpq service files (`service=` or `PGSERVICE`) are rejected by
the sandboxed `start` path because their configuration can name additional
files; use direct connection settings instead. The PostgreSQL data directory,
configuration directory, password files in the service account home, and the
socket directory itself are never revealed. Default memory and store-log
storage modes do not request `unix` or any PostgreSQL paths. For SMP,
PostgreSQL sandbox mode applies when either `store_queues` or `store_messages`
is `database`; for XFTP it applies when `store_files` is `database`.

The default server parent does not use `exec`, `error`, `proc`, or
`prot_exec`; the optional XFTP file worker uses a transient `prot_exec`
startup promise for the dynamic loader and drops it before serving. `init`,
`cert`, `delete`, and database import/export/delete commands are not
sandboxed because they create files, invoke `openssl`, or perform
administrative database work. The provided `rc.d` scripts pass
`--confirm-migrations up` so unattended PostgreSQL service starts can apply
forward migrations and refuse downgrades; back up the database before
restarting after an upgrade. The flag is accepted by the CLI in both variants
and has no effect when PostgreSQL storage is not selected.

The shared sandbox uses the pinned `haskell-openbsd` typed bindings; the
`xftp_server` service keeps direct file-store access by default. Setting
`SIMPLEX_PRIVSEP=1` in the service environment enables the experimental
file-store worker: the parent replaces its file-store unveil rule with
`unix`, `sendfd`, and `recvfd` promises, and a freshly executed worker
(`xftp-server: file-worker`) owns only the canonical absolute `[FILES] path`
root with its own `unveil` lock and pledge set. The configured path must be
absolute, canonical, free of symlink traversal, and separate from every other
unveiled path (including the configuration, log/state, static, web, and
PostgreSQL paths); overlapping paths reject startup instead of granting the
parent access through a parent directory. The worker has no `exec` or `error`
serving promise, uses `SCM_RIGHTS` descriptor passing, and fails closed if the
channel or path checks fail. Do not enable this mode for production until the
native checks in [native-validation.md](native-validation.md) pass.

Empty sandbox paths, paths containing NUL/CR/LF bytes, canonical root (`/`)
rules, invalid sandbox permissions, non-decimal or out-of-range PostgreSQL
ports, and Unix socket hosts containing control characters or `.`/`..`
components reject startup instead of widening access. Unveil permissions are
limited to `r`, `w`, and `c`; `x` is rejected because no execution promise is
requested.
If a `start` fails with a permissions error, check that
the configured directories exist, are real directories or symlinks with
accessible targets, and are owned by the service account, and check that the
configured PostgreSQL socket directory and TLS/password file paths are
accessible to the service account. Check the syslog output for the path
involved. Do not work around a failure by adding broad promises or removing
the sandbox; report the missing path or operation for native review. These
restrictions have been validated statically and still need native OpenBSD
startup, reload, transfer, PostgreSQL connection, and shutdown tests. The
configuration directory is revealed read-only as a whole; keep the offline CA
key out of it after initialization unless it is temporarily needed for the
documented `cert` procedure. See
[privilege-separation.md](privilege-separation.md) for the per-executable
phase/promise/path matrix.

## Upgrade and uninstall

Stop both services. Take consistent backups of `/etc/simplex`,
`/var/simplex`, the XFTP store if it is elsewhere, and the offline keys.
For PostgreSQL storage, also stop Chat or the services as applicable and
take a consistent `pg_dump` backup of each database before upgrading. Keep
copies of the previous binaries and configuration. Keep the configured XFTP
store path unchanged when restarting; if you must relocate it, plan the
state-log and file migration before starting the new instance because the
sandbox allows only the configured store path. Install the new files, review
any format changes, and restart both services. Confirm that the fingerprints
are unchanged and that clients can retrieve messages and files. If you roll
back after a format change, restore the compatible state or database backup
with the previous binary. Before upgrading Chat, close it and back up the
profile databases and their auxiliary files together, or take a PostgreSQL
dump when using the PostgreSQL variant.

To uninstall, run `rcctl stop` and `rcctl disable` for `smp_server` and
`xftp_server`. Remove the three binaries, three manual pages, and two
service scripts you installed. Keep the accounts, configuration, identities,
and state if you plan to reinstall. If using PostgreSQL, decide separately
whether to keep or drop the databases and schemas after taking a backup.
The `delete` and `init` subcommands can remove local data or change the
server identity; they do not remove PostgreSQL databases or schemas.
