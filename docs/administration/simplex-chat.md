# Use SimpleX Chat in a terminal

[Install a package](../getting-started/installation.md) for your system and
chosen profile store. Run Chat as your regular user. Neither local relay is
required. Use `man 1 simplex-chat` and `simplex-chat --help` to check the
options available in the installed variant.

## SQLite profile

For a private working directory and an explicit database prefix, run the
following commands as the profile owner.

```ksh
umask 077
mkdir -p "$HOME/.simplex/work" "$HOME/.simplex/work/tmp"
cd "$HOME/.simplex/work"
simplex-chat -d "$PWD/profile" --temp-folder "$PWD/tmp"
```

This example creates `profile_chat.db` and `profile_agent.db` under
`~/.simplex/work`. Repeat the same options to reopen that profile. With no
`-d`, the default prefix is `~/.simplex/simplex_v1`, producing
`simplex_v1_chat.db` and `simplex_v1_agent.db` in `~/.simplex`. A different
prefix can create an empty profile. Check the path before creating a new
identity if your contacts seem to be missing.

**SQLCipher encryption is optional.** The default database key is empty. For a
new encrypted profile supply a nonempty `--key` (`-k`) on the first run and
every subsequent run. Command arguments can expose a key to other processes and
shell history; evaluate this risk on shared systems. Keep recovery information
separately.

If Chat reports that a SQLite database is invalid or encrypted, it prompts for
the key with hidden terminal echo:

```text
Enter database encryption key (Ctrl-C to exit):
```

Entering a wrong key prompts again. Ctrl-C exits without changing the profile.
For an existing profile, take a closed backup of both database files before
using the commands in `/help db`, including key changes or tests. Database
encryption does not protect exported files, downloads or terminal output.

### SQLite migrations and backups

Chat asks before applying database migrations unless `--yes-migrate` (`-y`)
was supplied. Migrations are forward-looking for the profile format; back up
both databases before permitting a migration.

For the SQLite variant, migration backup behavior is enabled by default:

- The default backup copy is written next to each database as
  `<database-file>.bak`. A later migration overwrites that `.bak` file, so it
  is a convenience copy, not an archival backup.
- `--backup-directory DIR` writes the copy to `DIR` using the database
  filename. Prepare a private, writable directory first.
- `--disable-backup` disables the automatic migration copy. Use only when you
  have a verified external backup.
- `--disable-vacuum` skips the `VACUUM` normally run after migrations.
  Migrations use a file-backed temporary store for vacuuming; leave space for
  temporary files unless you disable it.

`--yes-migrate` confirms forward migrations only; downgrade prompts and
refusals are not bypassed by it. See [storage](storage.md) for migration
details and [backup and restore](backup-and-restore.md) for full backup
procedures.

## PostgreSQL profile

[Create a Chat database and role](services.md#postgresql-storage) before
starting. Use a private libpq password file or configured local peer
authentication. **Never include a password in `-d`.** Chat prints the
PostgreSQL connection string in the terminal at startup. Arguments can also
appear in shell history and process listings.

The following example assumes the local socket and the default role and
database. Omit `--create-schema` on later starts.

```ksh
umask 077
simplex-chat -d 'postgresql://simplex@/simplex_v1' \
    --schema-prefix simplex_v1 --create-schema
```

The two schemas are `simplex_v1_chat_schema` and `simplex_v1_agent_schema`.
`--create-schema` creates missing schemas; without it, both schemas must
already exist and belong to the connecting role. Use a different schema prefix
for each independent profile and record it with the database name. The default
pool size is one (`--pool-size` changes it). The PostgreSQL variant does not
offer SQLCipher encryption and requires the `pgcrypto` extension in the
database. Protect the server, connection and backups accordingly.

## Connect and send a message

On first use, follow the prompt to create a display name. Enter these commands
at the Chat prompt. Substitute the actual invitation and local contact name.

1. Alice enters `/connect` and shares the resulting invitation privately with
   Bob over an authenticated channel.
2. Bob enters `/connect INVITATION`. Wait for confirmation on both clients.
3. Alice checks `/contacts` and sends `@bob Hello`. Bob replies to Alice.
4. Type `/help` for topics, `/help groups` for group conversations or `/quit`
   to close the session cleanly.

## Transfer a file

Use a private working directory. Keep temporary files and the destination on
the same filesystem so Chat can rename completed downloads. Use
`--files-folder` for a dedicated attachment directory and `--temp-folder` for
temporary encrypted transfers. For example, Alice can send
`/file @bob ./notes.txt`. Bob checks the sender and size, then enters
`/fr 1 ./received.txt`, replacing `1` with the displayed transfer ID and
choosing an unused filename. Check progress with `/fstatus 1` or cancel with
`/fcancel 1`. See `/help files` for other commands.

## Choose relays

Chat has preset servers. To specify your own, obtain the full address from each
operator and check its CA fingerprint independently. For a profile using the
default database location and relays that allow new queues and uploads without
a password, substitute the actual addresses in this example.

```ksh
simplex-chat --server 'smp://FINGERPRINT@smp.example.org:5223' \
    --xftp-server 'xftp://FINGERPRINT@xftp.example.org:8443'
```

Quote multiple addresses as a single space-separated argument per option. The
[SMP setup](smp-server.md#first-start) generates a creation password. For a
restricted relay, the address includes `:PASSWORD` between the fingerprint and
`@`. Treat the full address as a credential. Command arguments can expose it in
process listings and shell history.

Selecting relays affects new queues and uploads. Contacts can still use other
servers. Existing connections, stored addresses and proxy behavior matter when
you need network isolation.

For a single command on an existing default profile, use
`simplex-chat -e '/help'`. The `-t` delay defaults to three seconds. Elapsed
time alone cannot establish that a message reached its recipient.

## Use Tor through SOCKS5

Start Tor separately and confirm that its SOCKS5 listener is available on
`127.0.0.1:9050`. On OpenBSD, install and start the official package if needed:

```ksh
doas pkg_add tor
doas rcctl enable tor
doas rcctl start tor
rcctl check tor
```

Add `-x` to your usual Chat startup options; for a default profile, run
`simplex-chat -x`. For another listener, use
`--socks-proxy=127.0.0.1:PORT` (IPv4 address and port, or `:PORT`) instead.

The SOCKS options in the pinned Chat client are:

| Option | Effect |
| --- | --- |
| `-x` | Use the default SOCKS5 proxy at `127.0.0.1:9050` with isolate-by-auth mode |
| `--socks-proxy VALUE` | Use a SOCKS5 proxy at `ipv4:port` or `:port` |
| `--socks-mode always` | Use the proxy for all relay connections (default) |
| `--socks-mode onion` | Use the proxy for onion hosts when no public host is available |
| `--host-mode public` | Prefer or require public hostnames |
| `--host-mode onion` | Prefer or require onion hosts via SOCKS |
| `--required-host-mode` | Refuse connections when the preferred host type is unavailable |

When `--host-mode` is omitted, a SOCKS proxy with isolate-by-auth authentication
(including `-x`) defaults to `onion`; other configurations default to
`public`. Check the startup message or enter `/network` to inspect settings.
You can change them at runtime with `/network`, for example
`/network socks=on socks-mode=always host-mode=onion required-host-mode`.
The SOCKS setting alone cannot establish that all application traffic uses
Tor; review DNS, proxy mode and relay hostnames.

## Troubleshooting

| Symptom | First checks |
| --- | --- |
| Profile seems empty or contacts are missing | Confirm the `-d` prefix and that both `_chat.db` and `_agent.db` files exist. A different prefix creates a new profile. |
| Invalid or encrypted database, or key prompt | Supply the matching SQLCipher key with `-k`/`--key` or at the hidden prompt. Confirm whether the profile was created with an empty key. Restore both databases and the key together if needed. |
| Migration refused or older binary cannot open profile | Check whether the newer format already migrated it. Back up, then restore the matching older package and both databases together; `--yes-migrate` only confirms forward migrations. |
| File transfer cannot rename or finish | Put `--temp-folder` on the same filesystem as the download destination, keep it private, and check free space and inodes. |
| PostgreSQL login fails | Check the connection string, role, database, schema prefix and ownership, `pgcrypto`, and the private password file. Omit `--create-schema` once the schemas exist. |

See [troubleshooting](troubleshooting.md#chat-profiles-keys-and-migrations) for
more detail.

## Changes and recovery

Close the client before copying databases and associated files. Include
attachments, `--files-folder` contents and exports. Keep PostgreSQL dumps and
any local attachments together. Review migration prompts before consenting.
Use `--yes-migrate` only after
[testing your backup](backup-and-restore.md). The `.bak` file created by SQLite
migrations is overwritten by later migrations; retain your own offline copy.

If a profile or key is lost, restore the matching pair of Chat databases (and
attachments) together with the old package if a migration format changed. See
[upgrading](../getting-started/upgrading.md) and
[troubleshooting](troubleshooting.md). Consult the
[upstream CLI guide](https://github.com/simplex-chat/simplex-chat/blob/3fd286b2a678121af3bea70f883f9d1da6317560/docs/CLI.md)
for additional examples; that link tracks the current unreleased upstream
snapshot. The historical `2026-12-27` package shipped an older manual and CLI.
