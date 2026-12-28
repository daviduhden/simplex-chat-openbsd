# Command reference overview

This page summarizes the installed command interfaces and points to the
shipped manuals and administration guides. The installed manual is
authoritative for the package version you have; use the
[simplex-chat(1)](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/man/simplex-chat.1),
[smp-server(1)](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/man/smp-server.1) and
[xftp-server(1)](https://github.com/daviduhden/simplex-chat-openbsd/blob/main/man/xftp-server.1) manuals, or `man 1` on the
host. Run a command with `-h` or `--help` to list its options.

## simplex-chat

`simplex-chat` is the interactive terminal client. It has no server-style
subcommands; it runs interactively by default and supports one-shot
execution with `-e`. The installed package selects SQLite or PostgreSQL
storage.

Major option groups:

- **Storage and migration:** `-d`/`--database`, `-k`/`--key`,
  `--create-schema`, `--schema-prefix`, `--pool-size`,
  `--backup-directory`, `--disable-backup`, `--disable-vacuum` and
  `-y`/`--yes-migrate`.
- **Relays and proxy:** `-s`/`--server`, `--xftp-server`, `-x`,
  `--socks-proxy`, `--socks-mode`, `--host-mode`,
  `--required-host-mode`, `--smp-proxy`, `--smp-proxy-fallback` and
  `--tcp-timeout`.
- **Paths and session:** `--files-folder`, `--temp-folder`,
  `--user-display-name`, `--mute`, `--chat-server-port`,
  `-e`/`--execute`, `-t`/`--time`, `-h`/`--help` and `-v`/`--version`.

For SQLite, `-d` is a path prefix; Chat appends `_chat.db` and
`_agent.db`. The default key is empty, so SQLCipher encryption is
optional. Supply a nonempty key on the first encrypted start and every
later start; arguments can expose keys in process listings and shell
history. For PostgreSQL, `-d` is a libpq connection string or URI and
`--create-schema` creates missing schemas. Do not put passwords in `-d`;
Chat prints connection strings at startup. Back up SQLite profiles or
the PostgreSQL database before migrations.

Interactive commands used in the guides include `/connect`, `/contacts`,
`/help`, `/help files`, `/quit`, `/file`, `/fr`, `/fstatus` and
`/fcancel`. See the [Chat guide](../administration/simplex-chat.md) for
profiles, relays, Tor/SOCKS, file transfer, backup and recovery.

Examples:

```ksh
umask 077
mkdir -p "$HOME/.simplex/work" "$HOME/.simplex/work/tmp"
simplex-chat -d "$HOME/.simplex/work/profile" \
    --temp-folder "$HOME/.simplex/work/tmp"
simplex-chat -e '/help'
simplex-chat --socks-proxy 127.0.0.1:9050 --socks-mode always
```

For the PostgreSQL variant, create missing schemas on the first start:

```ksh
simplex-chat -d 'postgresql://simplex@/simplex_v1' \
    --schema-prefix simplex_v1 --create-schema
```

At the prompt:

```text
/file @bob ./notes.txt
/fr 1 ./received.txt
```

## smp-server

`smp-server` relays encrypted SMP messages. Its administrative commands
run outside the serving pledge/unveil sandbox; `start` applies the
sandbox and runs in the foreground.

| Subcommand | Purpose |
| --- | --- |
| `init` | Create configuration and TLS credentials; clears configuration/state directories when the INI is absent |
| `start` | Read configuration, apply sandbox and run the relay; confirms database migrations on the service path |
| `cert` | Generate replacement online TLS credentials using the server CA |
| `delete` | Remove configuration and state recursively after confirmation; avoid on packaged service paths |
| `database import` | Import queue and message stores into PostgreSQL |
| `database export` | Write PostgreSQL stores to store logs |
| `database delete` | Print the psql command and schema removal statement |

Major options:

- `init`: `-a`/`--sign-algorithm` (packaged default `ED25519`),
  `--disable-store-log`, `--daily-stats`, `--ip`, `-n`/`--fqdn`,
  `--password` or `--no-password`, `--control-port`,
  `--socks-proxy`, `--own-domains`, `--source-code`, `--web-path`,
  `--disable-web`, `--accept-reports on|off` (required for
  non-interactive initialization) and `-y`/`--yes`.
- `start`: `--confirm-migrations up|down`, `--maintenance`,
  `--compact-log`, `--log-level` and `--skip-warnings`. The rc.d service
  runs `start --confirm-migrations up`. The option controls the PostgreSQL
  message store (interactive confirmation by default); the pinned SMP
  queue store always applies forward queue-schema migrations at startup
  and cannot be downgraded with `--confirm-migrations down`. `down`
  requires a verified backup and binary compatibility.
- `cert`: `-a` and `--cn`.
- `database`: `-d`/`--database`, `--schema`, `--pool-size` and
  `--table all|queues|messages`. These commands do not read
  `db_connection`, `db_schema` or `db_pool_size` from the INI. The default
  target is `postgresql://smp@/smp_server_store` with schema
  `smp_server`.

`init` clears the contents of the configuration and state directories when
the INI file is absent, generates a queue creation password unless disabled,
writes the configuration and TLS credentials, and lists generated transport
ports `5223` and `443`; remove `443` before an unprivileged start.
`--accept-reports` belongs to the current unreleased snapshot; the historical
`2026-12-27` package predates it and its shipped manual omits the option. It
defaults to `ED25519` because OpenBSD LibreSSL does not implement
`ED448`. Keep `ca.key` offline. The installed configuration is
`/etc/simplex/smp-server/smp-server.ini`; manual instances can use
`SMP_SERVER_CFG_PATH` and `SMP_SERVER_LOG_PATH`. See the
[SMP administration guide](../administration/smp-server.md) and
[configuration guide](../administration/configuration.md).

Examples:

```ksh
doas -u _simplexsmp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/smp-server init --yes --accept-reports off --disable-web -n smp.example.org'
```

Before starting SMP, replace `port = 5223,443` with `port = 5223` under
`[TRANSPORT]` in `/etc/simplex/smp-server/smp-server.ini`, review the other
settings and move `ca.key` offline. The `--accept-reports` option belongs to
the current unreleased snapshot; omit it for the historical `2026-12-27`
package. Then enable and start the service:

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

## xftp-server

`xftp-server` relays encrypted file uploads and downloads. Upstream
diagnostics sometimes call it `file-server`; the installed executable is
`xftp-server` and its configuration file is `file-server.ini`.

| Subcommand | Purpose |
| --- | --- |
| `init` | Create configuration and TLS credentials; clears configuration/log directories including a store inside them |
| `start` | Read configuration, apply sandbox and run the file relay; applies migrations in database mode |
| `cert` | Generate replacement online TLS credentials using the server CA |
| `delete` | Remove configuration and log directories after confirmation; a file store outside them remains |
| `database import` | Import store-log metadata into PostgreSQL; creates an absent schema and renames the old log with `.bak` |
| `database export` | Write PostgreSQL metadata to a new store log; refuses to overwrite an existing log |

Major options:

- `init`: `-p`/`--path` (store directory) and `-q`/`--quota` are
  required; also `-a`/`--sign-algorithm`, `--disable-store-log`,
  `--ip`, `-n`/`--fqdn` and `--web-path`.
- `start`: `--confirm-migrations up|down`. The rc.d service passes `up`.
- `cert`: `-a` and `--cn`.
- `database`: `import` and `export` use the connection and schema from
  the server configuration; stop the service and back up metadata and
  files together. Neither command moves file contents. Keep the file
  store path stable.

`init` generates configuration on port `443`; select an unprivileged port
such as `8443` before starting. New uploads are allowed without a
password by default; set `[AUTH] create_password` to restrict uploads and
`new_files = off` to refuse new uploads while keeping downloads. The
installed configuration is
`/etc/simplex/xftp-server/file-server.ini`; manual instances can use
`XFTP_SERVER_CFG_PATH` and `XFTP_SERVER_LOG_PATH`.

The experimental split worker is opt-in with `SIMPLEX_PRIVSEP=1` on
`start`; the default service leaves it unset for direct storage. It
requires a canonical, private, owned store root without overlapping
paths and never falls back to direct access. See the
[XFTP administration guide](../administration/xftp-server.md) and
[privilege matrix](../security/privilege-matrix.md).

Examples:

```ksh
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/xftp-server init -n xftp.example.org --path /var/simplex/xftp-files --quota 100gb'
```

Before starting XFTP, replace `port = 443` with an unprivileged port such as
`8443` under `[TRANSPORT]` in
`/etc/simplex/xftp-server/file-server.ini`, review upload access and move
`ca.key` offline. Then enable and start the service:

```ksh
doas rcctl enable xftp_server
doas rcctl start xftp_server
doas rcctl check xftp_server
```

Manual experimental split start:

```ksh
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; export SIMPLEX_PRIVSEP=1; exec /usr/local/bin/xftp-server start --confirm-migrations up'
```

## Related documentation

- [Chat administration](../administration/simplex-chat.md)
- [SMP relay administration](../administration/smp-server.md)
- [XFTP file server administration](../administration/xftp-server.md)
- [Configuration reference](../administration/configuration.md)
- [Configuration files](configuration-files.md)
- [Environment variables](environment-variables.md)
