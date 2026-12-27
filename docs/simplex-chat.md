# Use SimpleX Chat in a terminal

[Install a package](packaging.md) for your system and chosen profile
store. Run Chat as your regular user. Neither local relay is required.
Use `man 1 simplex-chat` and `simplex-chat --help` to check the options
available in the installed variant.

## SQLite profile

For a private working directory and an explicit database prefix, run
the following commands as the profile owner.

```ksh
umask 077
mkdir -p "$HOME/.simplex/work" "$HOME/.simplex/work/tmp"
cd "$HOME/.simplex/work"
simplex-chat -d "$PWD/profile" --temp-folder "$PWD/tmp"
```

This example creates `profile_chat.db` and `profile_agent.db` under
`~/.simplex/work`. Repeat the same options to reopen that profile. With
no `-d`, the default prefix is `~/.simplex/simplex_v1`. A different prefix
can create an empty profile. Check the path before creating a new identity
if your contacts seem to be missing.

**SQLCipher encryption is optional.** The default database key is empty.
For a new encrypted profile supply a nonempty `--key` on the first run
and every subsequent run. Command arguments can expose a key to other
processes and shell history. Evaluate this risk on shared systems. Keep
recovery information separately. For an existing profile, take a closed
backup of both files before using the commands in `/help db`. Database
encryption does not protect exported files, downloads or terminal output.

## PostgreSQL profile

[Create a Chat database and role](services.md#initialize-postgresql-and-roles)
before starting. Use a private libpq password file or configured local peer
authentication. **Never include a password in `-d`.** Chat prints the
PostgreSQL connection string in the terminal at startup. Arguments
can also appear in shell history and process listings.

The following example assumes the local socket and the
default role and database. Omit `--create-schema` on later starts.

```ksh
umask 077
simplex-chat -d 'postgresql://simplex@/simplex_v1' \
    --schema-prefix simplex_v1 --create-schema
```

The two schemas are `simplex_v1_chat_schema` and `simplex_v1_agent_schema`.
You can also create them in advance with the Chat role as owner. Use a
different schema prefix for each independent profile and record it with
the database name. The default pool size is one. The PostgreSQL variant
does not offer SQLCipher encryption. Protect the server, connection and
backups accordingly.

## Connect and send a message

On first use, follow the prompt to create a display name. Enter these
commands at the Chat prompt. Substitute the actual invitation and local
contact name.

1. Alice enters `/connect` and shares the resulting invitation privately
   with Bob over an authenticated channel.
2. Bob enters `/connect INVITATION`. Wait for confirmation on both clients.
3. Alice checks `/contacts` and sends `@bob Hello`. Bob replies to Alice.
4. Type `/help` for topics, `/help groups` for group conversations or
   `/quit` to close the session cleanly.

## Transfer a file

Use a private working directory. Keep temporary files and the destination
on the same filesystem so Chat can rename completed downloads. Use
`--files-folder` for a dedicated attachment directory. For example, Alice
can send `/file @bob ./notes.txt`. Bob checks the sender and size, then
enters `/fr 1 ./received.txt`, replacing `1` with the displayed transfer ID
and choosing an unused filename. Check progress with `/fstatus 1` or
cancel with `/fcancel 1`. See `/help files` for other commands.

## Choose relays

Chat has preset servers. To specify your own, obtain the full address
from each operator and check its CA fingerprint independently. For a
profile using the default database location and relays that allow new
queues and uploads without a password, substitute the actual addresses
in this example.

```ksh
simplex-chat --server 'smp://FINGERPRINT@smp.example.org:5223' \
    --xftp-server 'xftp://FINGERPRINT@xftp.example.org:8443'
```

Quote multiple addresses as a single space-separated argument per
option. The [SMP setup](smp-server.md#first-start) generates a creation
password. For a restricted relay, the address includes `:PASSWORD`
between the fingerprint and `@`. Treat the full address as a credential.
Command arguments can expose it in process listings and shell history.

Selecting relays affects new queues and uploads. Contacts can still
use other servers. Existing connections, stored addresses and proxy
behavior matter when you need network isolation.

For a single command on an existing default profile, use
`simplex-chat -e '/help'`. The `-t` delay defaults to three seconds.
Elapsed time alone cannot establish that a message reached its recipient.

## Use Tor through SOCKS5

Start Tor separately and confirm that its SOCKS5 listener is available
on `127.0.0.1:9050`. Add `-x` to your usual Chat startup options. For a
default profile, run `simplex-chat -x`. For another listener, use
`--socks-proxy=127.0.0.1:PORT` instead, substituting its port number.

Check the startup message or enter `/network` to inspect the active
settings. The default `--socks-mode always` selects the proxy for all
relay connections. With `--socks-mode onion`, other connections can go
directly to public relays. The SOCKS setting alone cannot establish
that all application traffic uses Tor.

## Changes and recovery

Close the client before copying databases and associated files. Include
attachments and exports. Keep PostgreSQL dumps and any local attachments
together. Review migration prompts before consenting. Use `--yes-migrate`
only after [testing your backup](services.md#backups-and-recovery).
Consult the [upstream CLI guide](https://github.com/simplex-chat/simplex-chat/blob/92ed3662d6602166cb83943c86fb42907726d404/docs/CLI.md)
for additional examples.
