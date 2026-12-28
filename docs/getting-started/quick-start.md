# Quick start

This page gives the shortest path for each component after you
[install](installation.md) the matching package and review
[requirements](requirements.md). Detailed configuration, storage and recovery
rules live in the administration guides linked below.

## Chat

Run Chat as your own user. No local relay is required.

### SQLite profile

The `sqlite` variant takes a filesystem prefix for `-d` and two local database
files. Use a private working directory:

```ksh
umask 077
mkdir -p "$HOME/.simplex/work" "$HOME/.simplex/work/tmp"
cd "$HOME/.simplex/work"
simplex-chat -d "$PWD/profile" --temp-folder "$PWD/tmp"
```

The default SQLite profile is unencrypted. Review SQLCipher key handling and
migration backups in the [Chat guide](../administration/simplex-chat.md#sqlite-profile)
before storing sensitive conversations.

### PostgreSQL profile

The `postgresql` variant takes a libpq connection string or URI for `-d` and
stores both schemas in PostgreSQL. Create the role and database first as
described in [services](../administration/services.md#postgresql-storage);
omit `--create-schema` after the schemas exist.

```ksh
umask 077
simplex-chat -d 'postgresql://simplex@/simplex_v1' \
    --schema-prefix simplex_v1 --create-schema
```

For either profile, choose a display name on first run. At the Chat prompt,
enter `/connect`, share the invitation privately with a contact, and have the
contact enter `/connect INVITATION`. Use `/help` for commands and `/quit` to
exit. See the [Chat guide](../administration/simplex-chat.md) for storage,
relay, transfer and Tor details.

## SMP relay

Create the service account and private directories, then initialize as that
account. Replace `smp.example.org` with the hostname clients will use.

```ksh
doas install -d -o root -g wheel -m 755 /etc/simplex /var/simplex
doas groupadd _simplexsmp
doas useradd -g _simplexsmp -d /var/empty -s /sbin/nologin _simplexsmp
doas install -d -m 700 -o _simplexsmp -g _simplexsmp \
    /etc/simplex/smp-server /var/simplex/smp-server
doas -u _simplexsmp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/smp-server init --yes --accept-reports off --disable-web -n smp.example.org'
```

The `--accept-reports` option belongs to the current unreleased snapshot;
omit it when initializing the 2026-12-27 package and follow that package's
shipped manual. Initialization prints the server address and a random queue
creation password. Protect the terminal, logs and forwarding destinations.
Record the fingerprint through a trusted channel, review the generated
`/etc/simplex/smp-server/smp-server.ini`, and replace the port list `5223,443`
with `5223` under `[TRANSPORT]`. Confirm `https`, `cert` and `key` under `[WEB]`
stay commented out for this setup, and set `[INFORMATION] source_code` to the
deployed source URL. Move `ca.key` offline as described in
[certificates](../administration/services.md#certificates).

```ksh
doas rcctl enable smp_server
doas rcctl start smp_server
doas rcctl check smp_server
```

Give clients an address such as
`smp://FINGERPRINT:PASSWORD@smp.example.org:5223` only after verifying the
fingerprint separately. See the [SMP guide](../administration/smp-server.md) for
persistence, PostgreSQL migration, proxy and resolver settings and link
reports.

## XFTP file server

Create the service account, private configuration/state directories and the
separate file store, then initialize. Replace the hostname and adjust the quota
for your capacity.

```ksh
doas install -d -o root -g wheel -m 755 /etc/simplex /var/simplex
doas groupadd _simplexxftp
doas useradd -g _simplexxftp -d /var/empty -s /sbin/nologin _simplexxftp
doas install -d -m 700 -o _simplexxftp -g _simplexxftp \
    /etc/simplex/xftp-server /var/simplex/xftp-server /var/simplex/xftp-files
doas -u _simplexxftp /bin/ksh -c \
    'umask 077; exec /usr/local/bin/xftp-server init -n xftp.example.org --path /var/simplex/xftp-files --quota 100gb'
```

Review `/etc/simplex/xftp-server/file-server.ini` before exposing the listener.
**New uploads are allowed without a password by default.** Set
`[AUTH] create_password` to a unique random value to restrict uploads, or
`new_files = off` to refuse new uploads while allowing downloads. Replace port
443 with an unprivileged port such as 8443 under `[TRANSPORT]`, check any
`[WEB]` listeners, set `[INFORMATION] source_code`, and move `ca.key` offline.

```ksh
doas rcctl enable xftp_server
doas rcctl start xftp_server
doas rcctl check xftp_server
```

Use the actual external port and a client address such as
`xftp://FINGERPRINT@xftp.example.org:8443` for the default unauthenticated
upload mode, or include `:PASSWORD` between the fingerprint and `@` when
`create_password` is configured. Confirm the fingerprint independently and
test an upload and download with two authorized clients. See
the [XFTP guide](../administration/xftp-server.md) for storage changes,
maintenance and the experimental split worker.

## Next steps

- [Services](../administration/services.md): service management, PostgreSQL,
  certificates, limits and logs
- [Configuration](../administration/configuration.md): complete INI keys and
  trust-store behavior
- [Storage](../administration/storage.md): backend comparison and migrations
- [Upgrading](upgrading.md) and
  [backup and restore](../administration/backup-and-restore.md)
- [Troubleshooting](../administration/troubleshooting.md)
